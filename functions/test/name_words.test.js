"use strict";

// Name words for NUB Trend's People tab.
// Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const {nameWords, sameWords} = require("../name_words");

test("full name and username become lower-case words", () => {
  assert.deepEqual(
    nameWords({fullName: "Yusuf Muhammad Oyigye", username: "digitaldoc"}),
    ["yusuf", "muhammad", "oyigye", "digitaldoc"],
  );
});

test("accents, dots and underscores are handled", () => {
  // One-letter pieces ("o", "n") are dropped.
  assert.deepEqual(nameWords({fullName: "Zoë  O'Neil", username: "zoe.o_n"}), ["zoe", "neil", "zoe.o_n"]);
});

test("no name gives no words; comparing lists works", () => {
  assert.deepEqual(nameWords({}), []);
  assert.ok(sameWords(["a1", "b2"], ["a1", "b2"]));
  assert.ok(!sameWords(["a1"], undefined));
  assert.ok(!sameWords(["a1"], ["b2"]));
});
