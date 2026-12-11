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

test("quotes must really be in the lecture", () => {
  assert.equal(V.quoteScore("Glucagon is secreted by alpha cells when blood glucose falls", all), 1);
  assert.ok(V.quoteScore("Glucagon is secreted by alpha cells when blood sugar falls", all) >= 0.9);
  assert.ok(V.quoteScore("Glucagon is made by the kidney during exercise only", all) < 0.9);
});

const good = {
  question: "Which cells secrete glucagon?",
  options: ["Alpha cells", "Beta cells", "Delta cells", "Follicular cells"],
  correctIndex: 0,
  explanation: "Glucagon is secreted by alpha cells when blood glucose falls.",
  sourceQuote: "Glucagon is secreted by alpha cells when blood glucose falls.",
  page: 3,
  topic: "Glucagon",
};

test("a good MCQ passes with its page", () => {
  const {kept, rejected} = V.checkMcqs([good], chunks);
  assert.equal(rejected.length, 0);
  assert.equal(kept.length, 1);
  assert.ok(kept[0].page >= 1 && kept[0].page <= 3);
  assert.equal(kept[0].strength, "strong");
});

test("bad MCQs are rejected for the right reason", () => {
  const cases = [
    [{...good, options: ["Alpha cells", "Beta cells", "Delta cells"]}, "needs 4 options"],
    [{...good, options: ["Alpha cells", "alpha cells", "Delta cells", "Beta cells"]}, "options repeat"],
    [{...good, options: ["Alpha cells", "Beta cells", "Delta cells", "All of the above"]}, "combined option"],
    [{...good, correctIndex: 4}, "no single correct answer"],
    [{...good, correctIndex: "two"}, "no single correct answer"],
    [{...good, explanation: ""}, "explanation missing"],
    [{...good, sourceQuote: "Glucagon is secreted by the liver at night."}, "quote not in lecture"],
    [{...good, correctIndex: 3}, "answer not backed by lecture"],
  ];
  for (const [item, reason] of cases) {
    const {kept, rejected} = V.checkMcqs([item], chunks);
    assert.equal(kept.length, 0, reason);
    assert.equal(rejected[0].reason, reason);
  }
});

test("duplicate MCQs are removed, also against earlier sets", () => {
  const again = {...good, question: "Which cells secrete the hormone glucagon?"};
  const {kept, rejected} = V.checkMcqs([good, again], chunks);
  assert.equal(kept.length, 1);
  assert.equal(rejected[0].reason, "duplicate");
  const later = V.checkMcqs([good], chunks, ["Which cells secrete glucagon?"]);
  assert.equal(later.kept.length, 0);
});

test("a paraphrased quote passes but is marked weak", () => {
  const item = {...good, sourceQuote: "Glucagon is secreted by alpha cells when blood sugar falls."};
  const {kept} = V.checkMcqs([item], chunks);
  assert.equal(kept.length, 1);
  assert.equal(kept[0].strength, "weak");
});

test("two defensible answers send the question to the AI check", () => {
  const item = {...good, question: "Which islet cells are named in the lecture?",
    sourceQuote: "The islets of Langerhans contain alpha, beta and delta cells.",
    explanation: "The islets of Langerhans contain alpha, beta and delta cells."};
  const {kept} = V.checkMcqs([item], chunks);
  assert.equal(kept.length, 1);
  assert.equal(kept[0].strength, "weak");
});

test("flashcards are checked the same way", () => {
  const cards = [
    {front: "Which zone of the adrenal cortex makes cortisol?", back: "Zona fasciculata",
      type: "basic", sourceQuote: "The zona fasciculata makes cortisol.", page: 6},
    {front: "Which zone of the adrenal cortex makes cortisol?", back: "Zona fasciculata",
      type: "basic", sourceQuote: "The zona fasciculata makes cortisol.", page: 6},
    {front: "What does insulin do to bone?", back: "Stimulates osteoclasts",
      type: "basic", sourceQuote: "Insulin stimulates osteoclasts in bone.", page: 2},
    {front: "Type 1 diabetes: ____ destruction of beta cells", back: "Autoimmune",
      type: "cloze", sourceQuote: "Type 1 diabetes is caused by autoimmune destruction of beta cells", page: 4},
  ];
  const {kept, rejected} = V.checkFlashcards(cards, chunks);
  assert.equal(kept.length, 2);
  assert.deepEqual(rejected.map((r) => r.reason), ["duplicate", "quote not in lecture"]);
  assert.equal(kept[1].type, "cloze");
});
