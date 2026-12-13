"use strict";

// ===================================================
// NUB TREND (server side)
//
// Why Cloud Functions: ranking needs every post, comment,
// reply, repost and like across Nubify. Doing that on
// phones would mean each student reading the whole posts
// collection. Instead:
//
// 1. Small triggers note each action once, as it happens:
//    nubifyTrendPost, nubifyTrendComment, nubifyTrendReply
//    and nubifyTrendLike write one trend_events record (who,
//    what kind, which topics) and, for posts, the post's
//    topics in trend_post_topics/{postId}.
// 2. nubifyTrendRank runs every 10 minutes. It reads only
//    the events since its last run, updates each topic's
//    decaying scores, and writes the Top 50 (rank, previous
//    rank, movement) into trending_topics. The app only
//    reads those 50 documents.
// 3. nubifyTrendRefresh (pull to refresh) runs the same
//    ranking at once, at most once a minute for everyone.
//
// Scoring: every action adds weight to two decaying scores,
// a fast one (half-life 1 hour) and a slow one (half-life
// 8 hours). Nothing resets at midnight: a topic keeps its
// place while people keep talking about it and slides down
// as its scores fade. Anti-spam: each person's repeated
// actions on the same topic count less and less (the 2nd
// counts half, the 3rd a third...), a topic needs at least
// two different people, and full strength needs about
// three or more recent people.
// ===================================================

const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {logger} = require("firebase-functions");
const {getFirestore, FieldValue, Timestamp} = require("firebase-admin/firestore");
const {extractTopics, bestDisplay} = require("./trend_topics");
const {MINUTE, HOUR, emptyState, applyEvent, trimState, rankStates} = require("./trend_scoring");

const REGION = "europe-west1";
const KEEP_SCORE = 0.05;
const MAX_TOPICS_PER_EVENT = 8;


function slim(topics) {
  const seen = new Map();
  for (const t of topics || []) {
    const k = String(t.k || t.key || "");
    if (!k || seen.has(k) || seen.size >= MAX_TOPICS_PER_EVENT) continue;
    const entry = {k, d: String(t.d || t.display || k).slice(0, 60), h: (t.h ?? t.hashtag) === true};
    // A person topic keeps whose profile it opens.
    if (t.u) entry.u = String(t.u);
    seen.set(k, entry);
  }
  return [...seen.values()];
}

// ---------------------------------------------------
// PEOPLE: @MENTIONS
//
// "@username" in a post, comment or reply (the same
// pattern the app uses) makes that person a topic,
// "@username", when the name belongs to a real account
// and is not the writer's own. In NUB Trend a trending
// person shows their picture and opens their profile.
// ---------------------------------------------------

const MENTION = /(?<![A-Za-z0-9_.@])@([A-Za-z][A-Za-z0-9_.]{1,19})/g;
const MAX_PEOPLE = 4;

function mentionedNames(text) {
  const names = new Set();
  for (const match of String(text || "").matchAll(MENTION)) {
    const name = match[1].replace(/\.+$/, "").toLowerCase();
    if (name.length >= 3) names.add(name);
    if (names.size >= MAX_PEOPLE) break;
  }
  return [...names];
}

async function uidForUsername(db, name) {
  const lock = await db.collection("usernames").doc(name).get();
  const uid = lock.exists ? String((lock.data() || {}).uid || "") : "";
  if (uid) return uid;
  // Older profiles from before the username locks.
  const older = await db.collection("users").where("usernameLower", "==", name).limit(1).get();
  return older.empty ? "" : older.docs[0].id;
}

async function personTopics(db, text, authorUid) {
  const topics = [];
  for (const name of mentionedNames(text)) {
    try {
      const uid = await uidForUsername(db, name);
      if (uid && uid !== authorUid) topics.push({k: `@${name}`, d: `@${name}`, h: false, u: uid});
    } catch (error) {
      logger.warn("NUB Trend mention lookup failed", {name, error: String(error)});
    }
  }
  return topics;
}

// ---------------------------------------------------
// 1. NOTING ACTIONS
// ---------------------------------------------------

async function recordEvent(db, uid, type, topics, postId) {
  const list = slim(topics);
  if (!uid || list.length === 0) return;
  await db.collection("trend_events").add({uid, type, postId: postId || "", topics: list, at: FieldValue.serverTimestamp()});
}

async function postTopics(db, postId) {
  if (!postId) return [];
  const snap = await db.collection("trend_post_topics").doc(postId).get();
  return snap.exists ? snap.get("topics") || [] : [];
}

// A post's topics: its own text, plus (for reposts) the
// topics of the original post.
async function topicsOfPost(db, post, knownOriginals) {
  const isRepost = post.isRepost === true;
  const ownText = isRepost ? String(post.repostText || post.repostCaption || "") : String(post.caption || "");
  const own = extractTopics(ownText);
  const people = await personTopics(db, ownText, String(post.uid || ""));
  let topics = slim([...people, ...own.map((t) => ({k: t.key, d: t.display, h: t.hashtag}))]);
  if (isRepost) {
    const originalId = String(post.rootOriginalPostId || post.originalPostId || post.sourcePostId || "");
    const original = knownOriginals && knownOriginals.has(originalId) ?
      knownOriginals.get(originalId) :
      await postTopics(db, originalId);
    topics = slim([...topics, ...original]);
  }
  return topics;
}

function postType(post) {
  if (post.isNUBuzz === true) return "nubuzz";
  if (post.isRepost === true) {
    return post.repostType === "quote" || String(post.repostText || "").trim() !== "" ? "quote" : "repost";
  }
  return "post";
}

exports.nubifyTrendPost = onDocumentCreated({document: "posts/{postId}", region: REGION}, async (event) => {
  const post = event.data ? event.data.data() : null;
  if (!post || !post.uid || post.isHidden === true) return;
  const db = getFirestore();
  const postId = event.params.postId;
  const topics = await topicsOfPost(db, post);
  if (topics.length === 0) return;
  await db.collection("trend_post_topics").doc(postId).set({
    postId,
    uid: String(post.uid),
    topicKeys: topics.map((t) => t.k),
    topics,
    isNUBuzz: post.isNUBuzz === true,
    isRepost: post.isRepost === true,
    createdAt: post.createdAt || FieldValue.serverTimestamp(),
  });
  await recordEvent(db, String(post.uid), postType(post), topics, postId);
});

async function onConversation(event, type) {
  const item = event.data ? event.data.data() : null;
  const uid = item ? String(item.uid || "") : "";
  if (!uid) return;
  const db = getFirestore();
  const text = String(item.text || "");
  const own = extractTopics(text).map((t) => ({k: t.key, d: t.display, h: t.hashtag}));
  const people = await personTopics(db, text, uid);
  const onPost = await postTopics(db, event.params.postId);
  await recordEvent(db, uid, type, [...people, ...own, ...onPost], event.params.postId);
}

exports.nubifyTrendComment = onDocumentCreated(
  {document: "posts/{postId}/comments/{commentId}", region: REGION},
  (event) => onConversation(event, "comment"),
);

exports.nubifyTrendReply = onDocumentCreated(
  {document: "posts/{postId}/comments/{commentId}/replies/{replyId}", region: REGION},
  (event) => onConversation(event, "reply"),
);

exports.nubifyTrendLike = onDocumentCreated({document: "posts/{postId}/likes/{uid}", region: REGION}, async (event) => {
  const db = getFirestore();
  const topics = await postTopics(db, event.params.postId);
  if (topics.length === 0) return;
  await recordEvent(db, event.params.uid, "like", topics, event.params.postId);
});

// ---------------------------------------------------
// 2. SCORING
// ---------------------------------------------------

function publicDoc(s, nowMs) {
  const state = s.state;
  const c = state.counts;
  const display = bestDisplay(state.variants) || state.key;
  return {
    topicId: state.key,
    displayName: display,
    // A person (@username): the app shows their picture
    // and opens their profile.
    isPerson: state.key.startsWith("@"),
    personUid: state.personUid || null,
    normalizedName: state.key,
    keywords: Object.keys(state.variants).slice(0, 8),
    postCount: (c.post || 0) + (c.nubuzz || 0) + (c.quote || 0) + (c.repost || 0),
    uniqueUserCount: Math.round(s.uniq),
    commentCount: c.comment || 0,
    replyCount: c.reply || 0,
    repostCount: c.repost || 0,
    quoteRepostCount: c.quote || 0,
    likeCount: c.like || 0,
    nubuzzCount: c.nubuzz || 0,
    recentActivityCount: Math.round(s.fast * 10) / 10,
    trendScore: Math.round(s.score * 100) / 100,
    previousTrendScore: Math.round((state.previousScore || 0) * 100) / 100,
    rank: state.rank,
    previousRank: state.previousRank,
    isNew: s.isNew === true,
    momentum: s.momentum,
    rankChangedAt: state.rankChangedAtMs ? Timestamp.fromMillis(state.rankChangedAtMs) : null,
    firstDetectedAt: Timestamp.fromMillis(state.firstAtMs),
    lastActivityAt: Timestamp.fromMillis(state.lastAtMs),
    updatedAt: Timestamp.fromMillis(nowMs),
  };
}

// ---------------------------------------------------
// 3. THE RANKING RUN
// ---------------------------------------------------

// First run only: counts the last 48 hours of posts, so the
// list is not empty on day one.
async function backfill(db, nowMs) {
  const since = Timestamp.fromMillis(nowMs - 48 * HOUR);
  const snap = await db.collection("posts").where("createdAt", ">=", since).orderBy("createdAt").limit(2000).get();
  const known = new Map();
  const events = [];
  let batch = db.batch();
  let pending = 0;
  for (const doc of snap.docs) {
    const post = doc.data();
    if (!post.uid || post.isHidden === true || !post.createdAt) continue;
    // Already noted by nubifyTrendPost (posted after deploy).
    const noted = await db.collection("trend_post_topics").doc(doc.id).get();
    if (noted.exists) {
      known.set(doc.id, noted.get("topics") || []);
      continue;
    }
    const topics = await topicsOfPost(db, post, known);
    if (topics.length === 0) continue;
    known.set(doc.id, topics);
    batch.set(db.collection("trend_post_topics").doc(doc.id), {
      postId: doc.id,
      uid: String(post.uid),
      topicKeys: topics.map((t) => t.k),
      topics,
      isNUBuzz: post.isNUBuzz === true,
      isRepost: post.isRepost === true,
      createdAt: post.createdAt,
    });
    if (++pending >= 400) {
      await batch.commit();
      batch = db.batch();
      pending = 0;
    }
    events.push({uid: String(post.uid), type: postType(post), topics, atMs: post.createdAt.toMillis()});
  }
  if (pending > 0) await batch.commit();
  return events;
}

async function runRanking(db) {
  const metaRef = db.collection("trend_state").doc("meta");
  const nowMs = Date.now();
  const lease = await db.runTransaction(async (tx) => {
    const snap = await tx.get(metaRef);
    const meta = snap.exists ? snap.data() : {};
    if (meta.runningUntil && meta.runningUntil.toMillis() > nowMs) return null;
    tx.set(metaRef, {runningUntil: Timestamp.fromMillis(nowMs + 4 * MINUTE)}, {merge: true});
    return {lastEventAt: meta.lastEventAt || null, firstRun: !meta.lastRunAt};
  });
  if (!lease) return {ran: false};

  try {
    const events = lease.firstRun ? await backfill(db, nowMs) : [];
    let last = lease.lastEventAt;
    for (let page = 0; page < 10; page++) {
      let query = db.collection("trend_events").orderBy("at").limit(2000);
      if (last) query = query.where("at", ">", last);
      const snap = await query.get();
      if (snap.empty) break;
      for (const doc of snap.docs) {
        const e = doc.data();
        if (e.at) events.push({uid: e.uid, type: e.type, topics: e.topics || [], atMs: e.at.toMillis()});
      }
      last = snap.docs[snap.docs.length - 1].get("at");
      if (snap.size < 2000) break;
    }
    events.sort((a, b) => a.atMs - b.atMs);

    // Topics touched now, plus everything still scoring.
    const states = new Map();
    const active = await db.collection("trend_topic_state").where("score", ">", KEEP_SCORE).get();
    for (const doc of active.docs) states.set(doc.id, doc.data());
    const missing = [...new Set(events.flatMap((e) => e.topics.map((t) => t.k)))].filter((k) => !states.has(k));
    for (let i = 0; i < missing.length; i += 100) {
      const refs = missing.slice(i, i + 100).map((k) => db.collection("trend_topic_state").doc(k));
      const docs = await db.getAll(...refs);
      docs.forEach((doc, j) => states.set(refs[j].id, doc.exists ? doc.data() : null));
    }
    const touched = new Set();
    for (const event of events) {
      for (const topic of event.topics) {
        let state = states.get(topic.k);
        if (!state) {
          state = emptyState(topic.k, event.atMs);
          states.set(topic.k, state);
        }
        applyEvent(state, event, topic);
        touched.add(topic.k);
      }
    }

    const all = [...states.values()].filter(Boolean);
    const before = new Map(all.map((s) => [s.key, s.rank]));
    const scored = rankStates(all, nowMs);

    let batch = db.batch();
    let pending = 0;
    const flush = async () => {
      if (pending > 0) await batch.commit();
      batch = db.batch();
      pending = 0;
    };
    for (const s of scored) {
      const changed = touched.has(s.state.key) || before.get(s.state.key) !== s.state.rank || s.state.rank !== null;
      if (!changed && s.score > KEEP_SCORE) {
        // Only the stored score moves; keep it for next time.
        batch.set(db.collection("trend_topic_state").doc(s.state.key), {score: s.score}, {merge: true});
        pending++;
      } else if (s.score <= KEEP_SCORE && s.state.rank === null) {
        // Faded away: forget it.
        batch.delete(db.collection("trend_topic_state").doc(s.state.key));
        batch.delete(db.collection("trending_topics").doc(s.state.key));
        pending += 2;
      } else {
        trimState(s.state, nowMs);
        batch.set(db.collection("trend_topic_state").doc(s.state.key), s.state);
        batch.set(db.collection("trending_topics").doc(s.state.key), publicDoc(s, nowMs));
        pending += 2;
      }
      if (pending >= 400) await flush();
    }
    await flush();

    // Old action records are no longer needed.
    const old = await db.collection("trend_events").where("at", "<", Timestamp.fromMillis(nowMs - 3 * 24 * HOUR)).limit(400).get();
    if (!old.empty) {
      const cleanup = db.batch();
      old.docs.forEach((d) => cleanup.delete(d.ref));
      await cleanup.commit();
    }

    const ranked = scored.filter((s) => s.state.rank !== null).length;
    await metaRef.set({
      lastEventAt: last || null,
      lastRunAt: Timestamp.fromMillis(nowMs),
      runningUntil: null,
      ranked,
      events: events.length,
    }, {merge: true});
    logger.info("NUB Trend ranked", {events: events.length, topics: scored.length, ranked});
    return {ran: true, ranked};
  } catch (error) {
    await metaRef.set({runningUntil: null}, {merge: true});
    throw error;
  }
}

exports.nubifyTrendRank = onSchedule(
  {schedule: "every 10 minutes", timeZone: "Africa/Cairo", region: REGION, timeoutSeconds: 300, memory: "512MiB"},
  async () => {
    await runRanking(getFirestore());
  },
);

// Pull to refresh: ranks now, at most once a minute for
// everyone (otherwise the latest ranking is already fresh).
exports.nubifyTrendRefresh = onCall({region: REGION, timeoutSeconds: 300, memory: "512MiB"}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in to continue.");
  const db = getFirestore();
  const meta = await db.collection("trend_state").doc("meta").get();
  const lastRun = meta.exists && meta.get("lastRunAt") ? meta.get("lastRunAt").toMillis() : 0;
  if (Date.now() - lastRun < MINUTE) return {ran: false, fresh: true};
  return runRanking(db);
});


// For tests.
exports._mentionedNames = mentionedNames;
exports._personTopics = personTopics;
exports._topicsOfPost = topicsOfPost;
