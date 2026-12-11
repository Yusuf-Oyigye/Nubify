"use strict";

// Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const T = require("../nubi_text");
const {makePdf, LECTURE} = require("./nubi_fixtures");

test("stems join word forms and keep medical words apart", () => {
  assert.equal(T.stem("secretion"), T.stem("secreted"));
  assert.equal(T.stem("secretes"), T.stem("secreted"));
  assert.equal(T.stem("hormones"), T.stem("hormone"));
  assert.notEqual(T.stem("hypothyroidism"), T.stem("hypothalamus"));
  assert.equal(T.stem("mellitus"), "mellitu");
  assert.deepEqual(T.terms("What is the insulin?"), ["insulin"]);
});

test("question levels follow the examples", () => {
  assert.equal(T.questionLevel("What is insulin?"), 1);
  assert.equal(T.questionLevel("Define glucagon."), 1);
  assert.equal(T.questionLevel("What is the function of the thyroid gland?"), 1);
  assert.equal(T.questionLevel("Compare Type 1 and Type 2 diabetes."), 2);
  assert.equal(T.questionLevel("Explain insulin secretion."), 2);
  assert.equal(T.questionLevel("Describe the functions of the adrenal cortex."), 2);
  assert.equal(T.questionLevel("Explain the entire mechanism of thyroid hormone synthesis."), 3);
  assert.equal(T.questionLevel("Describe the pathophysiology of diabetes mellitus."), 3);
  assert.equal(T.levelFor("What is insulin?", "steps"), 3);
  assert.equal(T.levelFor("Explain the mechanism", "simpler"), 1);
});

test("PDF pages are read one by one with their numbers", async () => {
  const pdf = makePdf([
    ["Insulin", "Insulin is secreted by beta cells of the pancreas."],
    ["Glucagon", "Glucagon is secreted by alpha cells and raises blood glucose."],
  ]);
  const out = await T.extractPages("lecture.pdf", pdf);
  assert.equal(out.pageCount, 2);
  assert.equal(out.pages.length, 2);
  assert.match(out.pages[0].text, /beta cells/);
  assert.match(out.pages[1].text, /alpha cells/);
  assert.equal(out.pages[1].n, 2);
});

test("a file that only pretends to be a PDF is refused", async () => {
  await assert.rejects(T.extractPages("x.pdf", Buffer.from("hello")), /not a real PDF/);
});

test("scanned pages are spotted", () => {
  const pages = [{n: 1, text: "A full page of real lecture text about the thyroid gland."}, {n: 2, text: " "}, {n: 3, text: "Fig."}];
  assert.deepEqual(T.scannedPages(pages), [2, 3]);
});

test("chunks keep page numbers and stay under the size limit", () => {
  const chunks = T.chunkPages(LECTURE);
  assert.ok(chunks.length >= 4);
  for (const c of chunks) {
    assert.ok(c.text.length <= 1300, `chunk ${c.i} too long`);
    assert.ok(c.pageStart >= 1 && c.pageEnd >= c.pageStart);
  }
  // Short slides are joined together.
  assert.ok(chunks.some((c) => c.pageEnd > c.pageStart));
  // A long page is split into more than one chunk, all with its page.
  const long = chunks.filter((c) => c.pageStart <= 5 && c.pageEnd >= 5);
  assert.ok(long.length >= 2);
});

test("retrieval finds the right pages and leaves unrelated ones out", () => {
  const chunks = T.chunkPages(LECTURE);
  const parsed = T.parseIndex(chunks.map(T.indexEntry));
  const scored = T.scoreChunks(parsed, T.queryWeights("What is glucagon?"));
  const picked = T.pickChunks(scored, 1);
  assert.ok(picked.length >= 1 && picked.length <= 2);
  const text = picked.map((i) => chunks[i].text).join(" ");
  assert.match(text, /glucagon/i);
  assert.doesNotMatch(text, /thyroglobulin/i);

  // A bigger question gets more context.
  const big = T.pickChunks(T.scoreChunks(parsed, T.queryWeights("Explain the entire mechanism of thyroid hormone synthesis")), 3);
  const bigText = big.map((i) => chunks[i].text).join(" ");
  assert.match(bigText, /iodide/i);
  assert.match(bigText, /thyroglobulin/i);
  assert.ok(big.length >= picked.length);

  // Nothing in the lecture: no context.
  const none = T.pickChunks(T.scoreChunks(parsed, T.queryWeights("Who won the football world cup?")), 1);
  assert.deepEqual(none, []);
});

test("level 1 context stays near 500 tokens", () => {
  const chunks = T.chunkPages(LECTURE);
  const parsed = T.parseIndex(chunks.map(T.indexEntry));
  const picked = T.pickChunks(T.scoreChunks(parsed, T.queryWeights("Define insulin")), 1);
  const text = T.contextText(picked.map((i) => chunks[i]), false);
  // About 4 characters per token.
  assert.ok(text.length <= 1800 + 40, `context ${text.length} chars`);
});

test("study chunks spread over the lecture and change with the seed", () => {
  // A longer lecture: the six pages three times over.
  const pages = [0, 1, 2].flatMap((k) => LECTURE.map((p) => ({n: p.n + k * 6, text: p.text})));
  const chunks = T.chunkPages(pages);
  const a = T.studyChunks(chunks, {count: 3, seed: 0, maxChars: 6000}).map((c) => c.i);
  const b = T.studyChunks(chunks, {count: 3, seed: 1, maxChars: 6000}).map((c) => c.i);
  assert.ok(a.length >= 2);
  assert.notDeepEqual(a, b);
});

test("Word and text files are split into parts", () => {
  const parts = T.splitIntoParts(("Paragraph about cortisol. ".repeat(40) + "\n\n").repeat(6));
  assert.ok(parts.length >= 2);
  assert.equal(parts[0].n, 1);
});
