"use strict";

// The Super Admin's new story is announced to everyone,
// at most once an hour. Run from the functions folder:
// npm test

const test = require("node:test");
const assert = require("node:assert");
const Module = require("node:module");
const {fakeAdmin} = require("./fake_firebase");

const {admin, db} = fakeAdmin();
const realLoad = Module._load;
Module._load = function(request, ...rest) {
  if (request === "firebase-admin") return admin;
  return realLoad.call(this, request, ...rest);
};

const {_tellEveryone} = require("../stories_notify");
const {ACTIONS, words} = require("../push_words");
const SUPER = "kLMNyzE7q9eoatfHuZrXZ7sb7vb2";

test("everyone else gets one notice from the Super Admin's own name", async () => {
  await db.doc(`users/${SUPER}`).set({fullName: "Yusuf Oyigye"});
  await db.doc("users/a").set({fullName: "A"});
  await db.doc("users/b").set({fullName: "B"});
  await db.doc("users/gone").set({fullName: "C", accountStatus: "suspended"});

  const t0 = Date.parse("2026-12-12T10:00:00Z");
  assert.equal(await _tellEveryone("s1", {uid: SUPER}, t0), 2);
  const notes = db.under("notifications/").map((n) => n.data);
  assert.deepEqual(notes.map((n) => n.receiverId).sort(), ["a", "b"]);
  assert.ok(notes.every((n) => n.senderId === SUPER && n.type === "storyAdded" && n.storyId === "s1"));

  // Another story 10 minutes later: no second notice.
  assert.equal(await _tellEveryone("s2", {uid: SUPER}, t0 + 10 * 60000), 0);
  // An hour later: a new notice.
  assert.equal(await _tellEveryone("s3", {uid: SUPER}, t0 + 61 * 60000), 2);
});

test("other people's stories send nothing", async () => {
  const before = db.under("notifications/").length;
  assert.equal(await _tellEveryone("s9", {uid: "a"}), 0);
  assert.equal(db.under("notifications/").length, before);
});

test("the pop-up uses the Super Admin's name in every language", () => {
  assert.equal(words(ACTIONS.storyAdded, "en", {name: "Yusuf Oyigye", female: false}), "Yusuf Oyigye added a new story");
  for (const lang of ["ar", "fr", "ha", "yo", "hi"]) {
    assert.match(words(ACTIONS.storyAdded, lang, {name: "Yusuf", female: false}), /Yusuf/);
  }
});
