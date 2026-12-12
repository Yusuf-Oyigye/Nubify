"use strict";

// Deleting a post removes everything attached to it, for
// everyone. Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const Module = require("node:module");
const {fakeAdmin} = require("./fake_firebase");

const {admin, db, bucket} = fakeAdmin();
const realLoad = Module._load;
Module._load = function(request, ...rest) {
  if (request === "firebase-admin") return admin;
  return realLoad.call(this, request, ...rest);
};

const {_cleanupPost} = require("../posts_cleanup");

test("a deleted post takes its comments, likes, saves and more with it", async () => {
  const post = {uid: "owner", isRepost: false, media: [{storagePath: "posts/owner/a.jpg"}]};
  bucket.files.set("posts/owner/a.jpg", {bytes: Buffer.from("x"), contentType: "image/jpeg"});
  bucket.files.set("posts/owner/keep.jpg", {bytes: Buffer.from("y"), contentType: "image/jpeg"});

  // Under the post.
  await db.doc("posts/p1/likes/liker").set({uid: "liker"});
  await db.doc("posts/p1/views/viewer").set({uid: "viewer"});
  await db.doc("posts/p1/comments/c1").set({uid: "writer", postId: "p1"});
  await db.doc("posts/p1/comments/c1/replies/r1").set({uid: "replier", postId: "p1"});
  await db.doc("posts/p1/comments/c1/likes/liker").set({uid: "liker"});
  // On people's profiles and lists.
  await db.doc("users/liker/likedPosts/p1").set({postId: "p1"});
  await db.doc("users/writer/commentActivity/comment_c1").set({postId: "p1"});
  await db.doc("users/replier/commentActivity/reply_r1").set({postId: "p1"});
  await db.doc("users/saver/savedPosts/p1").set({postId: "p1"});
  await db.doc("users/hider/hiddenPosts/p1").set({postId: "p1"});
  await db.doc("notifications/n1").set({postId: "p1", receiverId: "owner"});
  await db.doc("globalPins/p1").set({postId: "p1"});
  // Reposts.
  await db.doc("posts/rp").set({isRepost: true, rootOriginalPostId: "p1", repostType: "repost"});
  await db.doc("posts/qp").set({isRepost: true, rootOriginalPostId: "p1", repostType: "quote", repostText: "My view"});
  // Unrelated things stay.
  await db.doc("posts/other").set({uid: "x"});
  await db.doc("users/saver/savedPosts/other").set({postId: "other"});
  await db.doc("notifications/n2").set({postId: "other"});

  await _cleanupPost("p1", post);

  assert.equal(db.under("posts/p1/").length, 0, "everything under the post");
  for (const path of [
    "users/liker/likedPosts/p1", "users/writer/commentActivity/comment_c1",
    "users/replier/commentActivity/reply_r1", "users/saver/savedPosts/p1",
    "users/hider/hiddenPosts/p1", "notifications/n1", "globalPins/p1", "posts/rp",
  ]) {
    assert.equal((await db.doc(path).get()).exists, false, path);
  }
  assert.equal((await db.doc("posts/qp").get()).exists, true, "quote keeps its own words");
  assert.equal((await db.doc("posts/other").get()).exists, true);
  assert.equal((await db.doc("users/saver/savedPosts/other").get()).exists, true);
  assert.equal((await db.doc("notifications/n2").get()).exists, true);
  assert.equal(bucket.files.has("posts/owner/a.jpg"), false, "its photo is deleted");
  assert.equal(bucket.files.has("posts/owner/keep.jpg"), true);
});

test("deleting a repost never deletes the original's files", async () => {
  bucket.files.set("posts/owner/b.jpg", {bytes: Buffer.from("z"), contentType: "image/jpeg"});
  await _cleanupPost("rp2", {isRepost: true, media: [{storagePath: "posts/owner/b.jpg"}]});
  assert.equal(bucket.files.has("posts/owner/b.jpg"), true);
});
