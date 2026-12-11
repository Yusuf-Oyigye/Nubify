"use strict";
//===================================================
// NUBIFY REMINDERS
//
// Every evening at 18:00 Cairo time, everyone with
// Egyptian Arabic words due for review (words they have
// already studied) gets one notification: "12 Egyptian
// Arabic words are ready for today." Tapping it opens the
// course. The push itself is sent by nubifyPushNotification.
//===================================================

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {logger} = require("firebase-functions");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const REGION = "europe-west1";

exports.nubifyArabicReminder = onSchedule(
    {
      schedule: "0 18 * * *",
      timeZone: "Africa/Cairo",
      region: REGION,
      timeoutSeconds: 300,
      memory: "256MiB",
    },
    async () => {
      const db = getFirestore();
      // egyptianArabicProgress/{uid}/cards/{cardId}
      const due = await db.collectionGroup("cards")
          .where("dueAt", "<=", Timestamp.now())
          .limit(50000)
          .get();

      const counts = {};
      for (const doc of due.docs) {
        const progress = doc.ref.parent.parent;
        if (!progress || progress.parent.id !== "egyptianArabicProgress") continue;
        const card = doc.data();
        if (card.suspended === true || Number(card.reviewCount || 0) <= 0) continue;
        counts[progress.id] = (counts[progress.id] || 0) + 1;
      }

      const writer = db.bulkWriter();
      for (const [uid, count] of Object.entries(counts)) {
        const ref = db.collection("notifications").doc();
        writer.set(ref, {
          notificationId: ref.id,
          receiverId: uid,
          senderId: "system",
          type: "arabicReminder",
          message: "{count} Egyptian Arabic words are ready for today.",
          params: {count: String(count)},
          postId: null,
          repostPostId: null,
          commentId: null,
          replyId: null,
          storyId: null,
          isRead: false,
          createdAt: Timestamp.now(),
        });
      }
      await writer.close();
      logger.info("Egyptian Arabic reminders", {people: Object.keys(counts).length});
    },
);
