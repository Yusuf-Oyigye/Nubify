"use strict";

// New stories: the Super Admin's go to everyone, anyone
// else's only to their followers, at most once an hour per
// person. Run from the functions folder: npm test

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

const {_tellPeople} = require("../stories_notify");
const {ACTIONS, words} = require("../push_words");
const SUPER = "kLMNyzE7q9eoatfHuZrXZ7sb7vb2";

const notesFrom = (uid) => db.under("notifications/").map((n) => n.data).filter((n) => n.senderId === uid);

test("the Super Admin's story: every other active user, once an hour", async () => {
  await db.doc(`users/${SUPER}`).set({fullName: "Yusuf Oyigye"});
  await db.doc("users/a").set({fullName: "A", followers: ["b"]});
  await db.doc("users/b").set({fullName: "B"});
  await db.doc("users/c").set({fullName: "C", followers: []});
  await db.doc("users/gone").set({fullName: "D", accountStatus: "suspended"});

  const t0 = Date.parse("2026-12-13T10:00:00Z");
  assert.equal(await _tellPeople("s1", {uid: SUPER}, t0), 3);
  const notes = notesFrom(SUPER);
  assert.deepEqual(notes.map((n) => n.receiverId).sort(), ["a", "b", "c"]);
  assert.ok(notes.every((n) => n.type === "storyAdded" && n.storyId === "s1"));

  assert.equal(await _tellPeople("s2", {uid: SUPER}, t0 + 10 * 60000), 0, "10 minutes later: nothing");
  assert.equal(await _tellPeople("s3", {uid: SUPER}, t0 + 61 * 60000), 3, "an hour later: again");
});

test("anyone else's story: only their followers", async () => {
  const t0 = Date.parse("2026-12-13T12:00:00Z");
  assert.equal(await _tellPeople("s4", {uid: "a"}, t0), 1);
  assert.deepEqual(notesFrom("a").map((n) => n.receiverId), ["b"]);
  // Their own hour, separate from the Super Admin's.
  assert.equal(await _tellPeople("s5", {uid: "a"}, t0 + 5 * 60000), 0);
});

test("no followers: nobody is told, but the story still shows in the bar", async () => {
  assert.equal(await _tellPeople("s6", {uid: "c"}), 0);
  assert.equal(notesFrom("c").length, 0);
});

test("the pop-up uses the poster's name in every language", () => {
  assert.equal(words(ACTIONS.storyAdded, "en", {name: "Yusuf Oyigye", female: false}), "Yusuf Oyigye added a new story");
  for (const lang of ["ar", "fr", "ha", "yo", "hi"]) {
    assert.match(words(ACTIONS.storyAdded, lang, {name: "Yusuf", female: false}), /Yusuf/);
  }
});
