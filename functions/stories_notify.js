"use strict";

//===================================================
// SUPER ADMIN'S STORY: TELL EVERYONE
//
// When the Super Admin adds a story, every other user gets
// a notification (and a phone pop-up) from them, with their
// normal name and picture, like any other notification:
// "<name> added a new story". At most once an hour, so a
// few stories in a row do not flood people.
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

async function tellEveryone(storyId, story, nowMs = Date.now()) {
  if (!story || story.uid !== SUPER_ADMIN_UID) return 0;

  // Once an hour at most.
  const markRef = db.doc("platformConfig/superAdminStoryNotice");
  const go = await db.runTransaction(async (tx) => {
    const mark = await tx.get(markRef);
    const last = mark.exists ? Number(mark.data().lastSentMs || 0) : 0;
    if (nowMs - last < QUIET_MS) return false;
    tx.set(markRef, {lastSentMs: nowMs, storyId}, {merge: true});
    return true;
  });
  if (!go) return 0;

  const users = await db.collection("users").select("accountStatus").get();
  const receivers = users.docs
    .filter((u) => u.id !== SUPER_ADMIN_UID)
    .filter((u) => (u.data().accountStatus || "active") === "active")
    .map((u) => u.id);

  for (let i = 0; i < receivers.length; i += 400) {
    const batch = db.batch();
    for (const receiverId of receivers.slice(i, i + 400)) {
      const ref = db.collection("notifications").doc();
      batch.set(ref, {
        notificationId: ref.id,
        receiverId,
        senderId: SUPER_ADMIN_UID,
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
    const sent = await tellEveryone(event.params.storyId, story);
    if (sent) console.log("Super Admin story notice sent to", sent);
  },
);

// For tests.
exports._tellEveryone = tellEveryone;
