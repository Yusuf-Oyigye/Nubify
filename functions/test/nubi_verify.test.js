"use strict";

// Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const T = require("../nubi_text");
const V = require("../nubi_verify");
const {LECTURE} = require("./nubi_fixtures");

const chunks = T.chunkPages(LECTURE);
const all = T.contextText(chunks, false);
const pages = [1, 2, 3, 4, 5, 6];

test("an answer taken from the lecture is supported", () => {
  const answer = "Insulin is secreted by beta cells of the pancreas when blood glucose rises [p.2]. " +
    "It lowers blood glucose by increasing glucose uptake into muscle and fat through GLUT4 [p.2].";
  const s = V.answerSupport(answer, all, pages);
  assert.equal(s.checked, 2);
  assert.equal(V.answerVerdict(s, true), "supported");
});

test("an invented answer is caught", () => {
  const answer = "Insulin is produced by the adrenal medulla during sleep. " +
    "Its main effect is stimulating bone resorption by osteoclasts in elderly patients. " +
    "Normal levels are 450 units per litre.";
  const s = V.answerSupport(answer, all, pages);
  assert.ok(s.ratio < 0.35, `ratio ${s.ratio}`);
  assert.deepEqual(s.badNumbers, ["450"]);
  assert.equal(V.answerVerdict(s, true), "unsupported");
});

test("general knowledge after the marker is not held against the answer", () => {
  const answer = "Glucagon is secreted by alpha cells when blood glucose falls [p.3].\n" +
    "Not in your lecture: glucagon analogues are used as emergency treatment for severe hypoglycaemia in hospital settings.";
  const s = V.answerSupport(answer, all, pages);
  assert.equal(s.hasGeneralPart, true);
  assert.equal(V.answerVerdict(s, true), "supported");
});

test("a citation to a page that was not given is flagged", () => {
  const s = V.answerSupport("Glucagon is secreted by alpha cells when blood glucose falls [p.9].", all, [3]);
  assert.deepEqual(s.badCitations, [9]);
  assert.equal(V.answerVerdict(s, true), "partial");
});

test("no lecture text means a general answer", () => {
  const s = V.answerSupport("Anything at all here about many different things.", "", []);
  assert.equal(V.answerVerdict(s, false), "general");
});
