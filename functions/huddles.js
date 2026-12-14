//===================================================
// NUB HUDDLES BACKEND
//
// Firestore keeps the Huddle's state: who is inside,
// their roles, speaker requests and chat.
// LiveKit (a media server) carries the live audio.
// Huddles are audio only, like X (Twitter) Spaces:
// no camera and no screen sharing.
//===================================================

const crypto = require("node:crypto");
const {onCall, onRequest, HttpsError} =
  require("firebase-functions/v2/https");
const {defineSecret, defineString} = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const {getFirestore, FieldValue, Timestamp, AggregateField} = require("firebase-admin/firestore");
const {
  AccessToken,
  RoomServiceClient,
  TrackSource,
  WebhookReceiver,
} = require("livekit-server-sdk");
const R = require("./live_spaces_rules");

const REGION = "europe-west1";

// wss://live.your-name.duckdns.org (your own LiveKit server
// on Oracle Cloud; set in functions/.env)
const LIVEKIT_URL = defineString("LIVEKIT_URL");
const LIVEKIT_API_KEY = defineSecret("LIVEKIT_API_KEY");
const LIVEKIT_API_SECRET = defineSecret("LIVEKIT_API_SECRET");

const OPTIONS = {
  region: REGION,
  timeoutSeconds: 30,
  memory: "256MiB",
  secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET],
  enforceAppCheck: true,
};

// A host who drops out gets this long to come back before
// a co-host or speaker takes over. The room itself never
// ends just because the host is away while others remain.
const HOST_GRACE_MS = 3 * 60 * 1000;
const START_NOTIFY_GAP_MS = 30 * 60 * 1000;
const MAX_START_NOTIFICATIONS = 300;

// Room categories (the app shows them translated).
const CATEGORIES = ["general", "study", "campus", "sports", "music", "tech", "faith", "fun"];

const BUSY_MESSAGE = "The Live Spaces server is currently busy. Please try again shortly.";

//===================================================
// SMALL HELPERS
//===================================================

const db = () => getFirestore();

function huddleRef(huddleId) {
  return db().collection("huddles").doc(huddleId);
}

function requireUid(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  return request.auth.uid;
}

function cleanText(value, max) {
  return String(value || "").replace(/\s+/g, " ").trim().slice(0, max);
}

function cleanId(value) {
  const id = String(value || "").trim();
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) {
    throw new HttpsError("invalid-argument", "That Huddle link is not valid.");
  }
  return id;
}

function need(ok, message) {
  if (!ok) {
    throw new HttpsError("permission-denied", message);
  }
}

// LiveKit's server API uses https:// while apps connect with wss://.
function rooms() {
  const host = LIVEKIT_URL.value()
      .replace(/^wss:/, "https:")
      .replace(/^ws:/, "http:");
  return new RoomServiceClient(
      host,
      LIVEKIT_API_KEY.value(),
      LIVEKIT_API_SECRET.value(),
  );
}

//===================================================
// SETTINGS, ACTIVITY LOG AND SERVER LOAD
//===================================================

let configCache = null;
let configReadAt = 0;

// platformConfig/liveSpaces (read at most once a minute).
async function liveConfig() {
  if (configCache && Date.now() - configReadAt < R.MINUTE) {
    return configCache;
  }
  let data = null;
  try {
    const snap = await db().doc("platformConfig/liveSpaces").get();
    data = snap.exists ? snap.data() : null;
  } catch (error) {
    logger.warn("live spaces: settings not read, using defaults", error);
  }
  configCache = R.configFrom(data);
  configReadAt = Date.now();
  return configCache;
}

const COUNTERS = {
  created: "created",
  createFailed: "createFailed",
  limit: "limitRejected",
  capacity: "capacityRejected",
  disconnect: "disconnects",
  ended: "ended",
};

// One line in liveSpacesEvents (kept 30 days) and a
// counter in liveSpacesStats/{UTC day}, for the admin
// dashboard. Never stops the action it describes.
async function logEvent(type, fields = {}) {
  try {
    const now = Date.now();
    const day = R.utcDay(now);
    await Promise.all([
      db().collection("liveSpacesEvents").add({
        type,
        day,
        ...fields,
        at: FieldValue.serverTimestamp(),
      }),
      db().doc(`liveSpacesStats/${day}`).set({
        day,
        [COUNTERS[type] || type]: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true}),
    ]);
  } catch (error) {
    logger.warn("live spaces: event not logged", {type, error: String(error)});
  }
}

// What the server looks like right now, for the capacity
// check before a new room starts.
// Counted on the server (one small read however many rooms
// are live), not by reading every room.
async function capacityNow() {
  const [totals, health] = await Promise.all([
    db().collection("huddles").where("status", "==", "live").aggregate({
      rooms: AggregateField.count(),
      people: AggregateField.sum("participantCount"),
    }).get(),
    db().doc("liveSpacesServer/health").get(),
  ]);
  const h = health.exists ? health.data() : null;
  const t = totals.data();
  return {
    activeRooms: Number(t.rooms) || 0,
    totalParticipants: Number(t.people) || 0,
    health: h ? {
      ...h,
      reportedAtMs: h.reportedAt && h.reportedAt.toMillis ? h.reportedAt.toMillis() : NaN,
    } : null,
  };
}

function busyError(reason) {
  return new HttpsError("resource-exhausted", BUSY_MESSAGE, {busy: true, reason});
}

function allowanceReply(a) {
  return {
    limit: a.limit,
    used: a.used,
    remaining: a.remaining,
    resetsAt: new Date(a.resetsAtMs).toISOString(),
  };
}

// Join passes last until a little after the room ends.
function ttlSeconds(huddle) {
  const ends = huddle && huddle.expiresAt && huddle.expiresAt.toMillis ?
    huddle.expiresAt.toMillis() :
    Date.now() + 60 * R.MINUTE;
  return Math.max(5 * 60, Math.round((ends - Date.now()) / 1000) + 120);
}

function expired(huddle) {
  return Boolean(huddle && huddle.expiresAt && huddle.expiresAt.toMillis &&
    huddle.expiresAt.toMillis() <= Date.now());
}

async function profileOf(uid) {
  const snap = await db().collection("users").doc(uid).get();
  const data = snap.data() || {};

  return {
    name: cleanText(data.fullName || data.username || "Nubify user", 60),
    username: cleanText(data.username, 40),
    photoUrl: String(data.photoUrl || ""),
    followers: Array.isArray(data.followers) ? data.followers : [],
    following: Array.isArray(data.following) ? data.following : [],
  };
}

function participantDoc(uid, profile, role) {
  return {
    uid,
    name: profile.name,
    username: profile.username,
    photoUrl: profile.photoUrl,
    role,
    connected: false,
    handRaisedAt: null,
    speakerInviteBy: "",
    speakerInviteByName: "",
    joinedAt: FieldValue.serverTimestamp(),
    lastActiveAt: FieldValue.serverTimestamp(),
  };
}

//===================================================
// MEDIA PERMISSIONS PER ROLE
//
// Listeners can only listen, chat and react. Speakers
// can only send their voice. The media server itself
// enforces this, so nobody can take the stage without
// permission, and nobody can send video or a screen.
//===================================================

function permissionFor(role) {
  const sources = [];

  if (role !== "listener") {
    sources.push(TrackSource.MICROPHONE);
  }

  return {
    canSubscribe: true,
    canPublishData: true,
    canPublish: sources.length > 0,
    canPublishSources: sources,
    canUpdateMetadata: false,
    hidden: false,
  };
}

async function tokenFor(huddleId, huddle, uid, name, role) {
  const permission = permissionFor(role);
  // identity = the Firebase UID, so nobody can join as
  // someone else, and a second phone replaces the first
  // (one seat per person, never two).
  const token = new AccessToken(
      LIVEKIT_API_KEY.value(),
      LIVEKIT_API_SECRET.value(),
      {identity: uid, name, ttl: ttlSeconds(huddle)},
  );

  token.addGrant({
    roomJoin: true,
    room: huddleId,
    canSubscribe: true,
    canPublishData: true,
    canPublish: permission.canPublish,
    canPublishSources: permission.canPublishSources,
  });

  return token.toJwt();
}

// Changes what someone can send while they are connected.
async function applyLiveRole(huddleId, huddle, uid, role) {
  try {
    await rooms().updateParticipant(huddleId, uid, {
      permission: permissionFor(role),
    });
  } catch (error) {
    // Not connected right now; their next join token decides.
  }
}

async function muteTrack(huddleId, uid, source) {
  try {
    const info = await rooms().getParticipant(huddleId, uid);
    const tracks = (info.tracks || []).filter((t) => t.source === source);

    await Promise.all(
        tracks.map((t) => rooms().mutePublishedTrack(huddleId, uid, t.sid, true)),
    );
  } catch (error) {
    logger.info("huddles: nothing to mute", {huddleId, uid});
  }
}

//===================================================
// COUNTS SHOWN ON CARDS
//===================================================

async function refreshCounts(huddleId) {
  const ref = huddleRef(huddleId);
  const people = ref.collection("participants");

  const [all, listeners, first, snap] = await Promise.all([
    people.count().get(),
    people.where("role", "==", "listener").count().get(),
    people.orderBy("joinedAt").limit(5).get(),
    ref.get(),
  ]);

  if (!snap.exists || snap.data().status !== "live") {
    return;
  }

  const total = all.data().count;

  await ref.update({
    participantCount: total,
    speakerCount: total - listeners.data().count,
    peakParticipants: Math.max(snap.data().peakParticipants || 0, total),
    previewPhotos: first.docs
        .map((doc) => String(doc.data().photoUrl || ""))
        .filter((url) => url.startsWith("http")),
  });
}

//===================================================
// ROLE CHANGES
//===================================================

// The stage (host, co-hosts and speakers) holds at most
// maxSpeakers people. The count and the move happen in
// one transaction, so two approvals at the same moment
// can never make it 8.
async function setRole(huddleId, huddle, uid, role, config) {
  const ref = huddleRef(huddleId);
  const people = ref.collection("participants");
  const limits = config || await liveConfig();

  await db().runTransaction(async (tx) => {
    const [person, stage] = await Promise.all([
      tx.get(people.doc(uid)),
      tx.get(people.where("role", "in", R.STAGE_ROLES)),
    ]);
    if (!person.exists) {
      throw new HttpsError("not-found", "That person has left the Huddle.");
    }
    if (!R.stageHasRoom(person.data().role, role, stage.size, limits)) {
      throw new HttpsError(
          "resource-exhausted",
          `The stage is full (${limits.maxSpeakers} speakers). Someone has to step down first.`,
          {stageFull: true},
      );
    }
    tx.update(people.doc(uid), {
      role,
      handRaisedAt: null,
      speakerInviteBy: "",
      speakerInviteByName: "",
    });
    tx.update(ref, role === "cohost" ?
      {coHostIds: FieldValue.arrayUnion(uid)} :
      {coHostIds: FieldValue.arrayRemove(uid)});
  });

  await applyLiveRole(huddleId, huddle, uid, role);
}

async function transferHost(huddleId, huddle, newHostUid) {
  const ref = huddleRef(huddleId);
  const people = ref.collection("participants");
  const next = await people.doc(newHostUid).get();

  if (!next.exists) {
    return false;
  }

  await ref.update({
    hostId: newHostUid,
    hostName: next.data().name || "",
    hostPhotoUrl: next.data().photoUrl || "",
    hostAwaySince: null,
    coHostIds: FieldValue.arrayRemove(newHostUid),
  });
  await people.doc(newHostUid).update({role: "host"});
  await applyLiveRole(huddleId, huddle, newHostUid, "host");

  // The previous host, if still inside, becomes a co-host.
  const old = await people.doc(huddle.hostId).get();
  if (old.exists) {
    await people.doc(huddle.hostId).update({role: "cohost"});
    await ref.update({coHostIds: FieldValue.arrayUnion(huddle.hostId)});
    await applyLiveRole(huddleId, huddle, huddle.hostId, "cohost");
  }

  return true;
}

// Earliest co-host first, then the earliest speaker.
async function pickNextHost(huddleId) {
  const people = huddleRef(huddleId).collection("participants");

  for (const role of ["cohost", "speaker"]) {
    const snap = await people.where("role", "==", role).get();
    const sorted = snap.docs.sort((a, b) => {
      const ta = a.data().joinedAt ? a.data().joinedAt.toMillis() : 0;
      const tb = b.data().joinedAt ? b.data().joinedAt.toMillis() : 0;
      return ta - tb;
    });
    if (sorted.length) {
      return sorted[0].id;
    }
  }
  return null;
}

//===================================================
// ENDING
//
// Keeps a short summary (title, host, times, peak
// count). Live data like chat and participants is
// removed. Nothing is ever recorded.
//===================================================

async function deleteCollection(collection) {
  for (;;) {
    const page = await collection.limit(300).get();
    if (page.empty) {
      return;
    }
    const batch = db().batch();
    page.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
  }
}

async function endHuddle(huddleId, reason) {
  const ref = huddleRef(huddleId);
  const snap = await ref.get();

  if (!snap.exists || snap.data().status !== "live") {
    return;
  }

  const started = snap.data().startedAt ?
    snap.data().startedAt.toMillis() :
    Date.now();

  await ref.update({
    status: "ended",
    endedAt: FieldValue.serverTimestamp(),
    endedReason: reason,
    durationSeconds: Math.max(0, Math.round((Date.now() - started) / 1000)),
    participantCount: 0,
    speakerCount: 0,
  });

  // Everyone still inside is disconnected by closing the
  // media room.
  try {
    await rooms().deleteRoom(huddleId);
  } catch (error) {
    // Already closed.
  }

  await logEvent("ended", {huddleId, reason});
  await deleteCollection(ref.collection("participants"));
  await deleteCollection(ref.collection("chat"));
  await deleteCollection(ref.collection("invites"));
}

//===================================================
// WHO CAN JOIN
//===================================================

async function assertCanJoin(huddleId, huddle, uid, profile) {
  if (uid === huddle.hostId || (huddle.coHostIds || []).includes(uid)) {
    return;
  }

  const invited = await huddleRef(huddleId)
      .collection("invites").doc(uid).get();

  if (invited.exists || huddle.privacy === "everyone") {
    return;
  }

  if (huddle.privacy === "followers") {
    const connected = profile.following.includes(huddle.hostId) ||
      profile.followers.includes(huddle.hostId);
    need(connected, "This Huddle is only for people connected to the host.");
    return;
  }

  need(false, "This Huddle is invite only.");
}

//===================================================
// "YUSUF STARTED A HUDDLE" NOTIFICATIONS
//
// Only followers, at most 300, and at most once every
// 30 minutes per host, so nobody gets spammed.
//===================================================

async function notifyFollowersOfStart(huddleId, uid, profile, title, privacy) {
  if (privacy === "invite" || !profile.followers.length) {
    return;
  }

  const statsRef = db().collection("huddleHostStats").doc(uid);
  const stats = await statsRef.get();
  const last = stats.exists && stats.data().lastNotifiedAt ?
    stats.data().lastNotifiedAt.toMillis() :
    0;

  if (Date.now() - last < START_NOTIFY_GAP_MS) {
    return;
  }

  const receivers = profile.followers
      .filter((id) => typeof id === "string" && id && id !== uid)
      .slice(0, MAX_START_NOTIFICATIONS);

  for (let i = 0; i < receivers.length; i += 400) {
    const batch = db().batch();

    receivers.slice(i, i + 400).forEach((receiverId) => {
      const ref = db().collection("notifications").doc();
      batch.set(ref, {
        notificationId: ref.id,
        receiverId,
        senderId: uid,
        type: "huddleStarted",
        message: `${profile.name} started a Huddle: ${title}`,
        huddleId,
        isRead: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    await batch.commit();
  }

  await statsRef.set(
      {lastNotifiedAt: FieldValue.serverTimestamp()},
      {merge: true},
  );
}

//===================================================
// CREATE A HUDDLE
//===================================================

exports.huddleCreate = onCall(OPTIONS, async (request) => {
  const uid = requireUid(request);
  const data = request.data || {};
  const title = cleanText(data.title, 80);

  if (title.length < 3) {
    throw new HttpsError("invalid-argument", "Give your Huddle a title.");
  }

  // One live Huddle per host at a time.
  const existing = await db().collection("huddles")
      .where("hostId", "==", uid)
      .where("status", "==", "live")
      .limit(1)
      .get();

  if (!existing.empty) {
    throw new HttpsError(
        "failed-precondition",
        "You already have a live Huddle. End it before starting another.",
        {huddleId: existing.docs[0].id},
    );
  }

  const config = await liveConfig();
  const quotaRef = db().collection("huddleQuota").doc(uid);

  // 1. Quick checks (nothing is used up yet).
  const before = R.allowance((await quotaRef.get()).data(), config, Date.now());
  if (before.remaining <= 0) {
    await logEvent("limit", {uid});
    throw new HttpsError(
        "resource-exhausted",
        `You have reached your daily limit of ${before.limit} rooms. Try again tomorrow.`,
        {limitReached: true, ...allowanceReply(before)},
    );
  }
  const problem = R.capacityProblem({...await capacityNow(), config, nowMs: Date.now()});
  if (problem) {
    await logEvent("capacity", {uid, reason: problem});
    throw busyError(problem);
  }

  const profile = await profileOf(uid);
  const ref = db().collection("huddles").doc();
  const privacy = ["everyone", "followers", "invite"].includes(data.privacy) ?
    data.privacy :
    "everyone";
  const now = Date.now();

  const huddle = {
    huddleId: ref.id,
    title,
    description: cleanText(data.description, 300),
    topic: cleanText(data.topic, 40),
    category: CATEGORIES.includes(data.category) ? data.category : "general",
    privacy,
    hostId: uid,
    hostName: profile.name,
    hostPhotoUrl: profile.photoUrl,
    originalHostId: uid,
    coHostIds: [],
    bannedIds: [],
    status: "live",
    allowSpeakerRequests: data.allowSpeakerRequests !== false,
    chatEnabled: data.chatEnabled !== false,
    participantCount: 1,
    speakerCount: 1,
    peakParticipants: 1,
    previewPhotos: profile.photoUrl ? [profile.photoUrl] : [],
    hostAwaySince: null,
    emptySince: null,
    recording: false,
    // This room's limits, fixed when it starts.
    maxSpeakers: config.maxSpeakers,
    maxListeners: config.maxListeners,
    warnMinutesBeforeEnd: config.warnMinutesBeforeEnd,
    createdAt: FieldValue.serverTimestamp(),
    startedAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromMillis(now + config.maxMinutes * R.MINUTE),
    endedAt: null,
  };

  // 2. The media room. If this fails, nothing is used up.
  try {
    await rooms().createRoom({
      name: ref.id,
      emptyTimeout: config.emptyCloseMinutes * 60,
      departureTimeout: config.emptyCloseMinutes * 60,
      maxParticipants: config.maxSpeakers + config.maxListeners,
    });
  } catch (error) {
    logger.warn("live spaces: media room not created", error);
    await logEvent("createFailed", {uid, reason: "livekit"});
    throw busyError("livekit");
  }

  // 3. Use one of today's rooms and save the room, all at
  //    once. Two taps at the same moment are counted one
  //    after the other, so nobody gets a 4th room.
  let after;
  try {
    after = await db().runTransaction(async (tx) => {
      const [quota, live] = await Promise.all([
        tx.get(quotaRef),
        tx.get(db().collection("huddles").where("status", "==", "live")),
      ]);
      const a = R.allowance(quota.data(), config, Date.now());
      if (a.remaining <= 0) {
        throw new HttpsError(
            "resource-exhausted",
            `You have reached your daily limit of ${a.limit} rooms. Try again tomorrow.`,
            {limitReached: true, ...allowanceReply(a)},
        );
      }
      if (live.size >= config.maxActiveRooms) {
        throw busyError("rooms");
      }
      tx.set(quotaRef, {
        uid,
        day: a.day,
        count: a.used + 1,
        lastCreatedAt: FieldValue.serverTimestamp(),
      });
      tx.set(ref, huddle);
      tx.set(ref.collection("participants").doc(uid), participantDoc(uid, profile, "host"));
      return {...a, used: a.used + 1, remaining: a.remaining - 1};
    });
  } catch (error) {
    await rooms().deleteRoom(ref.id).catch(() => null);
    const details = error && error.details ? error.details : {};
    await logEvent(details.limitReached ? "limit" : details.busy ? "capacity" : "createFailed", {
      uid,
      reason: details.reason || (details.limitReached ? "daily" : String(error.message || error)).slice(0, 120),
    });
    throw error instanceof HttpsError ?
      error :
      new HttpsError("internal", "Could not start the room. Please try again.");
  }

  await logEvent("created", {uid, huddleId: ref.id});

  try {
    await notifyFollowersOfStart(ref.id, uid, profile, title, privacy);
  } catch (error) {
    logger.warn("huddles: start notifications failed", error);
  }

  return {
    huddleId: ref.id,
    url: LIVEKIT_URL.value(),
    token: await tokenFor(ref.id, huddle, uid, profile.name, "host"),
    role: "host",
    allowance: allowanceReply(after),
  };
});

//===================================================
// HOW MANY ROOMS CAN I START TODAY?
//===================================================

exports.huddleAllowance = onCall(OPTIONS, async (request) => {
  const uid = requireUid(request);
  const config = await liveConfig();
  const quota = await db().collection("huddleQuota").doc(uid).get();
  const a = R.allowance(quota.data(), config, Date.now());
  let busy = false;
  try {
    busy = Boolean(R.capacityProblem({...await capacityNow(), config, nowMs: Date.now()}));
  } catch (error) {
    logger.warn("live spaces: capacity not checked", error);
  }
  return {
    ...allowanceReply(a),
    busy,
    enabled: config.enabled,
    maxSpeakers: config.maxSpeakers,
    maxListeners: config.maxListeners,
    maxMinutes: config.maxMinutes,
  };
});

//===================================================
// JOIN A HUDDLE (always as a listener, unless you are
// the host or a co-host coming back)
//===================================================

exports.huddleJoin = onCall(OPTIONS, async (request) => {
  const uid = requireUid(request);
  const huddleId = cleanId(request.data && request.data.huddleId);
  const ref = huddleRef(huddleId);
  const snap = await ref.get();

  if (!snap.exists) {
    throw new HttpsError("not-found", "This Huddle has ended.", {ended: true});
  }

  const huddle = snap.data();

  if (huddle.status !== "live") {
    throw new HttpsError(
        "failed-precondition",
        "This Huddle has ended.",
        {ended: true},
    );
  }

  if (expired(huddle)) {
    await endHuddle(huddleId, "expired");
    throw new HttpsError("failed-precondition", "This Huddle has ended.", {ended: true});
  }

  need(
      !(huddle.bannedIds || []).includes(uid),
      "You were removed from this Huddle.",
  );

  const profile = await profileOf(uid);
  await assertCanJoin(huddleId, huddle, uid, profile);

  let role = "listener";
  if (uid === huddle.hostId) {
    role = "host";
  } else if ((huddle.coHostIds || []).includes(uid)) {
    role = "cohost";
  }

  const personRef = ref.collection("participants").doc(uid);
  const before = await personRef.get();
  const doc = participantDoc(uid, profile, role);

  if (before.exists && before.data().joinedAt) {
    doc.joinedAt = before.data().joinedAt;
    // Coming back keeps your place on the stage.
    if (R.onStage(before.data().role) && role === "listener") {
      doc.role = before.data().role;
      role = doc.role;
    }
  }

  // Someone new needs a free listener seat. (The media
  // server also refuses anyone past speakers + listeners.)
  if (!before.exists && role === "listener") {
    const limits = await liveConfig();
    const maxListeners = Number(huddle.maxListeners) || limits.maxListeners;
    const listeners = await ref.collection("participants")
        .where("role", "==", "listener").count().get();
    if (listeners.data().count >= maxListeners) {
      throw new HttpsError(
          "resource-exhausted",
          "This Huddle is full. Try again when someone leaves.",
          {roomFull: true},
      );
    }
  }

  await personRef.set(doc);

  await ref.update(role === "host" ?
    {hostAwaySince: null, emptySince: null} :
    {emptySince: null});

  await refreshCounts(huddleId);

  return {
    huddleId,
    url: LIVEKIT_URL.value(),
    token: await tokenFor(huddleId, huddle, uid, profile.name, role),
    role,
  };
});

//===================================================
// EVERYTHING ELSE PEOPLE DO INSIDE A HUDDLE
//===================================================

exports.huddleAction = onCall(OPTIONS, async (request) => {
  const uid = requireUid(request);
  const data = request.data || {};
  const huddleId = cleanId(data.huddleId);
  const action = String(data.action || "");
  const ref = huddleRef(huddleId);
  const snap = await ref.get();

  if (!snap.exists || snap.data().status !== "live") {
    throw new HttpsError(
        "failed-precondition",
        "This Huddle has ended.",
        {ended: true},
    );
  }

  const huddle = snap.data();
  if (expired(huddle)) {
    await endHuddle(huddleId, "expired");
    throw new HttpsError("failed-precondition", "This Huddle has ended.", {ended: true});
  }
  const config = await liveConfig();
  const limits = {...config, maxSpeakers: Number(huddle.maxSpeakers) || config.maxSpeakers};
  const people = ref.collection("participants");
  const meSnap = await people.doc(uid).get();
  const me = meSnap.exists ? meSnap.data() : null;
  const myRole = me ? me.role : "";
  const isHost = uid === huddle.hostId;
  const isManager = isHost || myRole === "cohost";

  if (action === "leave") {
    await people.doc(uid).delete();

    const patch = {};
    if (isHost) {
      patch.hostAwaySince = FieldValue.serverTimestamp();
    }
    if (Object.keys(patch).length) {
      await ref.update(patch);
    }

    await refreshCounts(huddleId);
    return {ok: true};
  }

  need(me !== null, "Join the Huddle first.");

  const targetUid = data.targetUid ? cleanId(data.targetUid) : uid;
  const targetRef = people.doc(targetUid);
  const targetSnap = targetUid === uid ? meSnap : await targetRef.get();
  const target = targetSnap.exists ? targetSnap.data() : null;

  const needTarget = () => {
    if (!target) {
      throw new HttpsError("not-found", "That person has left the Huddle.");
    }
  };

  // Co-hosts can manage speakers and listeners, but never
  // the host or other co-hosts.
  const canModerate = (role) => isHost ?
    role !== "host" :
    myRole === "cohost" && (role === "speaker" || role === "listener");

  switch (action) {
    case "raiseHand":
      need(huddle.allowSpeakerRequests, "Speaker requests are turned off.");
      need(myRole === "listener", "You can already speak.");
      await people.doc(uid).update({handRaisedAt: FieldValue.serverTimestamp()});
      break;

    case "lowerHand":
      await people.doc(uid).update({handRaisedAt: null});
      break;

    case "approveRequest":
      need(isManager, "Only the host or a co-host can do that.");
      needTarget();
      need(target.role === "listener", "They can already speak.");
      await setRole(huddleId, huddle, targetUid, "speaker", limits);
      break;

    case "declineRequest":
      need(isManager, "Only the host or a co-host can do that.");
      needTarget();
      await targetRef.update({handRaisedAt: null});
      break;

    case "inviteToSpeak": {
      need(isManager, "Only the host or a co-host can invite speakers.");
      needTarget();
      need(target.role === "listener", "They can already speak.");
      const stage = await people.where("role", "in", R.STAGE_ROLES).count().get();
      if (!R.stageHasRoom("listener", "speaker", stage.data().count, limits)) {
        throw new HttpsError(
            "resource-exhausted",
            `The stage is full (${limits.maxSpeakers} speakers). Someone has to step down first.`,
            {stageFull: true},
        );
      }
      await targetRef.update({
        speakerInviteBy: uid,
        speakerInviteByName: me.name || "",
      });
      break;
    }

    case "acceptSpeakerInvite":
      need(Boolean(me.speakerInviteBy), "This invitation has expired.");
      need(myRole === "listener", "You can already speak.");
      await setRole(huddleId, huddle, uid, "speaker", limits);
      break;

    case "declineSpeakerInvite":
      await people.doc(uid).update({
        speakerInviteBy: "",
        speakerInviteByName: "",
      });
      break;

    case "leaveAsSpeaker":
      need(!isHost, "As the host, hand the Huddle over or end it instead.");
      need(myRole !== "listener", "You are already listening.");
      await setRole(huddleId, huddle, uid, "listener", limits);
      break;

    case "moveToListeners":
      needTarget();
      need(target.role !== "listener" && canModerate(target.role),
          "You can't move this person.");
      await setRole(huddleId, huddle, targetUid, "listener", limits);
      break;

    case "muteSpeaker":
      needTarget();
      need(canModerate(target.role), "You can't mute this person.");
      await muteTrack(huddleId, targetUid, TrackSource.MICROPHONE);
      break;

    case "makeCoHost":
      need(isHost, "Only the host can add co-hosts.");
      needTarget();
      need(target.role !== "host", "That's already the host.");
      await setRole(huddleId, huddle, targetUid, "cohost", limits);
      break;

    case "removeCoHost":
      need(isHost, "Only the host can remove co-hosts.");
      needTarget();
      need(target.role === "cohost", "They are not a co-host.");
      await setRole(huddleId, huddle, targetUid, "speaker", limits);
      break;

    case "makeHost":
      need(isHost, "Only the host can hand over the Huddle.");
      needTarget();
      need(target.role !== "host" && target.role !== "listener",
          "Make them a speaker or co-host first.");
      await transferHost(huddleId, huddle, targetUid);
      break;

    case "removeParticipant":
      needTarget();
      need(canModerate(target.role), "You can't remove this person.");
      if (data.block === true) {
        await ref.update({
          bannedIds: FieldValue.arrayUnion(targetUid),
          coHostIds: FieldValue.arrayRemove(targetUid),
        });
      }
      await targetRef.delete();
      try {
        await rooms().removeParticipant(huddleId, targetUid);
      } catch (error) {
        // Already disconnected.
      }
      break;

    case "updateSettings": {
      need(isHost, "Only the host can change Huddle settings.");

      const patch = {};
      for (const key of [
        "chatEnabled",
        "allowSpeakerRequests",
      ]) {
        if (typeof data[key] === "boolean") {
          patch[key] = data[key];
        }
      }
      if (!Object.keys(patch).length) {
        break;
      }
      await ref.update(patch);

      // Update what current speakers are allowed to send.
      const fresh = {...huddle, ...patch};
      const speakers = await people
          .where("role", "in", ["cohost", "speaker"])
          .get();
      await Promise.all(speakers.docs.map((doc) =>
        applyLiveRole(huddleId, fresh, doc.id, doc.data().role)));
      break;
    }

    case "end":
      need(isHost, "Only the host can end this Huddle.");
      await endHuddle(huddleId, "host");
      return {ok: true};

    default:
      throw new HttpsError("invalid-argument", "Unknown Huddle action.");
  }

  await refreshCounts(huddleId);
  return {ok: true};
});

//===================================================
// LIVEKIT WEBHOOK — instant presence updates
//
// LiveKit calls this when people connect or drop.
// "participant_left" only arrives after LiveKit's own
// reconnection window, so short network blips do not
// remove anyone.
//===================================================

exports.huddleWebhook = onRequest(
    {region: REGION, secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET]},
    async (req, res) => {
      let event;
      try {
        const receiver = new WebhookReceiver(
            LIVEKIT_API_KEY.value(),
            LIVEKIT_API_SECRET.value(),
        );
        event = await receiver.receive(
            req.rawBody.toString("utf8"),
            req.get("Authorization"),
        );
      } catch (error) {
        res.status(401).send("invalid signature");
        return;
      }

      const huddleId = event.room && event.room.name;
      const uid = event.participant && event.participant.identity;

      if (!huddleId || !/^[A-Za-z0-9_-]{1,128}$/.test(huddleId)) {
        res.status(200).send("ok");
        return;
      }

      const ref = huddleRef(huddleId);

      try {
        if (event.event === "room_finished") {
          await endHuddle(huddleId, "empty");
        } else if (event.event === "participant_joined" && uid) {
          const [person, snap] = await Promise.all([
            ref.collection("participants").doc(uid).get(),
            ref.get(),
          ]);
          const huddle = snap.data();
          const allowed = person.exists && huddle &&
            huddle.status === "live" &&
            !(huddle.bannedIds || []).includes(uid);

          if (!allowed) {
            // Someone reused an old token after being removed.
            await rooms().removeParticipant(huddleId, uid).catch(() => null);
          } else {
            await person.ref.update({
              connected: true,
              lastActiveAt: FieldValue.serverTimestamp(),
            });
            if (uid === huddle.hostId) {
              await ref.update({hostAwaySince: null});
            }
          }
        } else if (
          (event.event === "participant_left" ||
            event.event === "participant_connection_aborted") && uid
        ) {
          const snap = await ref.get();
          const huddle = snap.data();
          await ref.collection("participants").doc(uid).delete();

          // Lost signal or the app was killed (not "Leave").
          if (event.event === "participant_connection_aborted") {
            await logEvent("disconnect", {huddleId, uid});
          }

          if (huddle && huddle.status === "live") {
            const patch = {};
            if (uid === huddle.hostId) {
              patch.hostAwaySince = FieldValue.serverTimestamp();
            }
            if (Object.keys(patch).length) {
              await ref.update(patch);
            }
            await refreshCounts(huddleId);
          }
        }
      } catch (error) {
        logger.warn("huddles: webhook handling failed", error);
      }

      res.status(200).send("ok");
    },
);


//===================================================
// SAFETY NET — every 2 minutes
//
// Runs inside nubifyGameSweep (games.js), which already
// runs every 2 minutes, so Live Spaces needs no extra
// paid scheduler job.
// 1. Ends rooms that reached their time (60 minutes).
// 2. Ends rooms nobody has been in for 5 minutes (in case
//    the media server's own "empty" signal was missed).
// 3. Removes "ghost" participants whose phone died or lost
//    signal (in case a webhook was missed).
// 4. If the host has been gone for 3 minutes, a co-host
//    (or the longest speaker) takes over. The room never
//    ends just because the host is away while others are
//    still inside.
// 5. Deletes activity log lines older than 30 days.
//===================================================

async function runHuddleMaintenance() {
  const config = await liveConfig();
  const live = await db().collection("huddles")
      .where("status", "==", "live")
      .limit(100)
      .get();

  for (const doc of live.docs) {
    const huddleId = doc.id;
    let huddle = doc.data();

    try {
      if (expired(huddle)) {
        await endHuddle(huddleId, "expired");
        continue;
      }

      let inRoom;
      try {
        const present = await rooms().listParticipants(huddleId);
        inRoom = new Set(present.map((p) => p.identity));
      } catch (error) {
        // The media room is gone, so the Huddle is over.
        await endHuddle(huddleId, "closed");
        continue;
      }

      // Nobody connected: close after emptyCloseMinutes.
      if (inRoom.size === 0) {
        const since = huddle.emptySince && huddle.emptySince.toMillis ?
          huddle.emptySince.toMillis() :
          0;
        if (!since) {
          await doc.ref.update({emptySince: FieldValue.serverTimestamp()});
        } else if (Date.now() - since >= config.emptyCloseMinutes * R.MINUTE) {
          await endHuddle(huddleId, "empty");
          continue;
        }
      } else if (huddle.emptySince) {
        await doc.ref.update({emptySince: null});
      }

      // Only when LiveKit and Nubify disagree on how many
      // people are inside is the list read (cheap with many
      // rooms: usually the counts match and nothing is read).
      let changed = false;
      let hostGone = false;
      if (inRoom.size !== (Number(huddle.participantCount) || 0)) {
        changed = true;
        const people = await doc.ref.collection("participants").get();
        const cutoff = Date.now() - 90 * 1000;

        for (const person of people.docs) {
          const joined = person.data().joinedAt ?
            person.data().joinedAt.toMillis() :
            0;
          if (!inRoom.has(person.id) && joined < cutoff) {
            await person.ref.delete();
            if (person.id === huddle.hostId) {
              hostGone = true;
            }
          }
        }
      }

      if (hostGone && !huddle.hostAwaySince) {
        await doc.ref.update({hostAwaySince: FieldValue.serverTimestamp()});
        await refreshCounts(huddleId);
        continue;
      }

      if (huddle.hostAwaySince) {
        huddle = (await doc.ref.get()).data();
        const away = huddle.hostAwaySince ?
          Date.now() - huddle.hostAwaySince.toMillis() :
          0;
        if (away > HOST_GRACE_MS) {
          const next = await pickNextHost(huddleId);
          if (next) {
            await transferHost(huddleId, huddle, next);
            changed = true;
          }
        }
      }

      if (changed) {
        await refreshCounts(huddleId);
      }
    } catch (error) {
      logger.warn("huddles: maintenance failed", {huddleId, error: String(error)});
    }
  }

  // Old activity log lines.
  try {
    const old = await db().collection("liveSpacesEvents")
        .where("at", "<", Timestamp.fromMillis(Date.now() - 30 * 24 * 60 * R.MINUTE))
        .limit(200)
        .get();
    if (!old.empty) {
      const batch = db().batch();
      old.docs.forEach((d) => batch.delete(d.ref));
      await batch.commit();
    }
  } catch (error) {
    logger.warn("live spaces: old events not removed", error);
  }
}

//===================================================
// SERVER HEALTH (from your Oracle server)
//
// livekit/health_report.py on the LiveKit server sends
// its processor, memory and network use here every
// minute. The request is signed with the LiveKit API
// secret (HMAC-SHA256), so nobody else can send fake
// numbers. Room and participant counts come straight
// from LiveKit. The result is liveSpacesServer/health,
// shown on the admin dashboard and used by the capacity
// check before new rooms start.
//===================================================

function validSignature(rawBody, header, secret) {
  const expected = crypto.createHmac("sha256", secret).update(rawBody).digest("hex");
  const given = String(header || "").replace(/^sha256=/, "");
  return given.length === expected.length &&
    crypto.timingSafeEqual(Buffer.from(given), Buffer.from(expected));
}

function num(v, min, max) {
  const n = Number(v);
  return Number.isFinite(n) ? Math.min(max, Math.max(min, n)) : null;
}

exports.huddleServerHealth = onRequest(
    {region: REGION, secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET]},
    async (req, res) => {
      if (req.method !== "POST" ||
        !validSignature(req.rawBody || Buffer.from(""), req.get("X-Nubify-Signature"), LIVEKIT_API_SECRET.value())) {
        res.status(401).send("invalid signature");
        return;
      }
      const body = req.body || {};
      const sentAt = Number(body.sentAtMs);
      // Old or replayed reports are ignored.
      if (!Number.isFinite(sentAt) || Math.abs(Date.now() - sentAt) > 5 * R.MINUTE) {
        res.status(400).send("stale");
        return;
      }

      let rooms_ = 0;
      let participants = 0;
      let publishers = 0;
      let livekitUp = true;
      try {
        const list = await rooms().listRooms();
        rooms_ = list.length;
        for (const r of list) {
          participants += Number(r.numParticipants) || 0;
          publishers += Number(r.numPublishers) || 0;
        }
      } catch (error) {
        livekitUp = false;
      }

      const health = {
        cpuPercent: num(body.cpuPercent, 0, 100),
        ramPercent: num(body.ramPercent, 0, 100),
        ramUsedMb: num(body.ramUsedMb, 0, 10000000),
        ramTotalMb: num(body.ramTotalMb, 0, 10000000),
        netInKbps: num(body.netInKbps, 0, 100000000),
        netOutKbps: num(body.netOutKbps, 0, 100000000),
        uptimeSeconds: num(body.uptimeSeconds, 0, 1e10),
        livekitUp: livekitUp && body.livekitUp !== false,
        rooms: rooms_,
        participants,
        audioTracks: publishers,
        reportedAt: FieldValue.serverTimestamp(),
      };
      await db().doc("liveSpacesServer/health").set(health);

      // Daily peaks for the dashboard.
      const day = R.utcDay(Date.now());
      const statsRef = db().doc(`liveSpacesStats/${day}`);
      await db().runTransaction(async (tx) => {
        const s = (await tx.get(statsRef)).data() || {};
        tx.set(statsRef, {
          day,
          peakCpuPercent: Math.max(Number(s.peakCpuPercent) || 0, health.cpuPercent || 0),
          peakRamPercent: Math.max(Number(s.peakRamPercent) || 0, health.ramPercent || 0),
          peakNetOutKbps: Math.max(Number(s.peakNetOutKbps) || 0, health.netOutKbps || 0),
          peakRooms: Math.max(Number(s.peakRooms) || 0, rooms_),
          peakParticipants: Math.max(Number(s.peakParticipants) || 0, participants),
        }, {merge: true});
      });

      res.status(200).send("ok");
    },
);

// For games.js (the shared 2-minute sweep) and tests.
exports.runHuddleMaintenance = runHuddleMaintenance;
exports.liveSpacesSecrets = [LIVEKIT_API_KEY, LIVEKIT_API_SECRET];
exports._validSignature = validSignature;
