"use strict";

// NUB Trend people: "@username" of a real account (not the
// writer) becomes a person topic that opens their profile.
// Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const {fakeAdmin} = require("./fake_firebase");
const {emptyState, applyEvent, rankStates} = require("../trend_scoring");

const {db} = fakeAdmin();
const {_mentionedNames, _personTopics, _topicsOfPost} = require("../trends");

test("finds @names the same way the app does", () => {
  assert.deepEqual(_mentionedNames("Well done @DigitalDoc. and @oyi! mail a@b.com @x"), ["digitaldoc", "oyi"]);
  assert.deepEqual(_mentionedNames("no names here"), []);
});

test("only real accounts, never the writer", async () => {
  await db.doc("usernames/digitaldoc").set({uid: "u1", username: "digitaldoc"});
  await db.doc("users/u2").set({usernameLower: "oldname"});
  const topics = await _personTopics(db, "@digitaldoc @oldname @nobody @me", "u9");
  assert.deepEqual(topics.map((t) => [t.k, t.u]), [["@digitaldoc", "u1"], ["@oldname", "u2"]]);
  const own = await _personTopics(db, "it's me @digitaldoc", "u1");
  assert.equal(own.length, 0);
});

test("a post mentioning someone carries the person topic", async () => {
  const topics = await _topicsOfPost(db, {uid: "u5", caption: "Shout out to @digitaldoc for the Anatomy Exam notes"});
  const person = topics.find((t) => t.k === "@digitaldoc");
  assert.ok(person, "person topic");
  assert.equal(person.u, "u1");
  assert.ok(topics.some((t) => t.k === "anatomyexamnote" || t.k.startsWith("anatomyexam")));
});

test("two people mentioning someone puts them in the ranking with their profile", () => {
  const now = Date.parse("2026-12-13T10:00:00Z");
  const state = emptyState("@digitaldoc", now);
  const topic = {k: "@digitaldoc", d: "@digitaldoc", h: false, u: "u1"};
  applyEvent(state, {uid: "a", type: "post", atMs: now}, topic);
  applyEvent(state, {uid: "b", type: "comment", atMs: now}, topic);
  const [scored] = rankStates([state], now);
  assert.equal(scored.state.rank, 1);
  assert.equal(scored.state.personUid, "u1");
});
