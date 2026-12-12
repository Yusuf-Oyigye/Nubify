"use strict";

//===================================================
// DELETED POSTS: EVERYTHING ATTACHED GOES TOO
//
// When a post is deleted (by its owner or by an admin),
// this removes, for everyone:
// - its comments, replies, likes, reactions and views
//   (everything stored under posts/{postId});
// - each liker's "liked posts" entry and each writer's
//   "comments" entry on their profile;
// - saved and hidden entries, notifications about it,
//   its pin and its trend record;
// - plain reposts of it (quote reposts keep the words
//   their author wrote, and stay hidden as before);
// - its photos and videos in Storage.
//===================================================

const admin = require("firebase-admin");
const {onDocumentDeleted} = require("firebase-functions/v2/firestore");

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

async function deleteAll(refs) {
  const unique = [...new Map(refs.map((r) => [r.path, r])).values()];
  for (let i = 0; i < unique.length; i += 400) {
    const batch = db.batch();
    for (const ref of unique.slice(i, i + 400)) batch.delete(ref);
    await batch.commit();
  }
  return unique.length;
}

function isPlainRepost(post) {
  return post.isRepost === true &&
    post.repostType !== "quote" &&
    !String(post.repostText || "").trim();
}

async function cleanupPost(postId, post) {
  const postRef = db.doc(`posts/${postId}`);
  const refs = [];

  // People who liked or reacted: their "liked posts" list.
  const likes = await postRef.collection("likes").get();
  for (const like of likes.docs) {
    refs.push(db.doc(`users/${like.id}/likedPosts/${postId}`));
  }

  // Comments and replies: each writer's profile "comments" tab.
  const comments = await postRef.collection("comments").get();
  for (const comment of comments.docs) {
    const uid = comment.data().uid;
    if (uid) refs.push(db.doc(`users/${uid}/commentActivity/comment_${comment.id}`));
    const replies = await comment.ref.collection("replies").get();
    for (const reply of replies.docs) {
      const replier = reply.data().uid;
      if (replier) refs.push(db.doc(`users/${replier}/commentActivity/reply_${reply.id}`));
    }
  }

  // Saved and hidden lists.
  for (const group of ["savedPosts", "hiddenPosts", "commentActivity"]) {
    const snap = await db.collectionGroup(group).where("postId", "==", postId).get();
    refs.push(...snap.docs.map((d) => d.ref));
  }

  // Notifications about the post.
  for (const field of ["postId", "repostPostId"]) {
    const snap = await db.collection("notifications").where(field, "==", postId).get();
    refs.push(...snap.docs.map((d) => d.ref));
  }

  // Pin and trend record.
  refs.push(db.doc(`globalPins/${postId}`), db.doc(`trend_post_topics/${postId}`));

  // Plain reposts of an original post (each one cleans up
  // after itself the same way when it is deleted).
  if (post.isRepost !== true) {
    for (const field of ["rootOriginalPostId", "originalPostId"]) {
      const snap = await db.collection("posts").where(field, "==", postId).get();
      for (const doc of snap.docs) {
        if (isPlainRepost(doc.data())) refs.push(doc.ref);
      }
    }
  }

  const removed = await deleteAll(refs);

  // Everything stored under the post itself.
  await db.recursiveDelete(postRef);

  // Its own photos and videos (a repost shares the
  // original's files, so it never deletes them).
  if (post.isRepost !== true) {
    const bucket = admin.storage().bucket();
    for (const item of Array.isArray(post.media) ? post.media : []) {
      const path = item && (item.storagePath || item.path);
      if (typeof path === "string" && path.startsWith("posts/")) {
        await bucket.file(path).delete().catch(() => {});
      }
    }
  }

  return removed;
}

exports.nubifyPostCleanup = onDocumentDeleted(
  {document: "posts/{postId}", region: "europe-west1", timeoutSeconds: 300},
  async (event) => {
    const post = event.data ? event.data.data() || {} : {};
    const removed = await cleanupPost(event.params.postId, post);
    console.log("Post cleaned up", event.params.postId, removed);
  },
);

// For tests.
exports._cleanupPost = cleanupPost;
