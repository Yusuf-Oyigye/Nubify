"use strict";

//===================================================
// NEW STORY: TELL PEOPLE
//
// When someone adds a story, a notification (and a phone
// pop-up) goes out from them, with their own name and
// picture: "<name> added a new story".
// - The Super Admin's story: every other user.
// - Anyone else's story: only the people who follow them.
// Everyone else still sees the story in the story bar.
// At most once an hour per person, so a few stories in a
// row do not flood anyone.
// (The function keeps its first name, nubifySuperAdminStory.)
//===================================================

const admin = require("firebase-admin");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

// Same account as the Super Admin in admin.js.
const SUPER_ADMIN_UID = "kLMNyzE7q9eoatfHuZrXZ7sb7vb2";
const QUIET_MS = 60 * 60 * 1000;

async function receiversFor(uid) {
  if (uid === SUPER_ADMIN_UID) {
    const users = await db.collection("users").select("accountStatus").get();
    return users.docs
      .filter((u) => u.id !== uid)
      .filter((u) => (u.data().accountStatus || "active") === "active")
      .map((u) => u.id);
  }
  const author = await db.doc(`users/${uid}`).get();
  const followers = author.exists && Array.isArray(author.data().followers)
    ? author.data().followers
    : [];
  return [...new Set(followers.map(String))].filter((id) => id && id !== uid);
}

async function tellPeople(storyId, story, nowMs = Date.now()) {
  const uid = story && typeof story.uid === "string" ? story.uid : "";
  if (!uid) return 0;

  const receivers = await receiversFor(uid);
  if (!receivers.length) return 0;

  // Once an hour at most per person.
  const markRef = db.doc(`storyNotices/${uid}`);
  const go = await db.runTransaction(async (tx) => {
    const mark = await tx.get(markRef);
    const last = mark.exists ? Number(mark.data().lastSentMs || 0) : 0;
    if (nowMs - last < QUIET_MS) return false;
    tx.set(markRef, {lastSentMs: nowMs, storyId}, {merge: true});
    return true;
  });
  if (!go) return 0;

  for (let i = 0; i < receivers.length; i += 400) {
    const batch = db.batch();
    for (const receiverId of receivers.slice(i, i + 400)) {
      const ref = db.collection("notifications").doc();
      batch.set(ref, {
        notificationId: ref.id,
        receiverId,
        senderId: uid,
        type: "storyAdded",
        message: "added a new story.",
        storyId,
        postId: null,
        isRead: false,
        createdAt: admin.firestore.Timestamp.fromMillis(nowMs),
      });
    }
    await batch.commit();
  }
  return receivers.length;
}

exports.nubifySuperAdminStory = onDocumentCreated(
  {document: "stories/{storyId}", region: "europe-west1", timeoutSeconds: 300},
  async (event) => {
    const story = event.data ? event.data.data() : null;
    const sent = await tellPeople(event.params.storyId, story);
    if (sent) console.log("New story notice sent to", sent);
  },
);

// For tests.
exports._tellPeople = tellPeople;
