"use strict";

//===================================================
// NUBi CHECKS: comparing a tutor answer with the
// student's own lecture. Plain rules (no AI), so it is
// cheap, fast and gives the same result every time. Only
// an answer that clearly does not match gets one more AI
// try (see nubiAsk in nubi_learning.js).
//===================================================

const T = require("./nubi_text");

// Where an answer starts to use general knowledge
// (the tutor is told to write this line).
const GENERAL_MARKER = /not in your lecture/i;

const DEFAULTS = Object.freeze({
  sentenceOverlap: 0.5, // a sentence is backed when half its terms are in the lecture
  answerGood: 0.6, // share of backed sentences for "supported"
  answerLow: 0.35, // below this the answer is tried again
});

function stripMarkdown(text) {
  return String(text || "")
    .replace(/\[(?:p\.|part )\s*\d+(?:\s*-\s*\d+)?\]/gi, " ")
    .replace(/[*_`#>|]/g, " ");
}

function sentencesOf(text) {
  return String(text || "")
    .split(/(?<=[.!?])\s+|\n+/)
    .map((s) => s.trim())
    .filter(Boolean);
}

// Numbers that carry facts (doses, values, percentages):
// two or more digits, or decimals. List numbers ("1.") and
// page citations are ignored.
function numbersIn(text) {
  const clean = String(text || "")
    .replace(/\[(?:p\.|part )\s*\d+(?:\s*-\s*\d+)?\]/gi, " ")
    .replace(/^\s*\d+[.)]\s/gm, " ");
  return [...new Set((clean.match(/\d+(?:[.,]\d+)?/g) || [])
    .filter((n) => n.length >= 2 || /[.,]/.test(n))
    .map((n) => n.replace(",", ".")))];
}

function citedPages(text) {
  const pages = [];
  for (const m of String(text || "").matchAll(/\[(?:p\.|part )\s*(\d+)(?:\s*-\s*(\d+))?\]/gi)) {
    const a = Number(m[1]);
    const b = Number(m[2] || m[1]);
    for (let p = a; p <= Math.min(b, a + 50); p++) pages.push(p);
  }
  return [...new Set(pages)];
}

function overlap(termsA, setB) {
  if (!termsA.length) return 0;
  return termsA.filter((t) => setB.has(t)).length / termsA.length;
}

// How much of an answer can be found in the lecture text
// that was given to the model. Only the part before
// "Not in your lecture:" is checked.
function answerSupport(answer, context, pagesGiven, limits = {}) {
  const t = {...DEFAULTS, ...limits};
  const cut = String(answer || "").search(GENERAL_MARKER);
  const lecturePart = cut >= 0 ? answer.slice(0, cut) : String(answer || "");
  const known = new Set(T.terms(context));

  let checked = 0;
  let supported = 0;
  const weak = [];
  for (const sentence of sentencesOf(lecturePart)) {
    const terms = T.uniqueTerms(stripMarkdown(sentence));
    if (terms.length < 4) continue;
    checked++;
    if (overlap(terms, known) >= t.sentenceOverlap) {
      supported++;
    } else {
      weak.push(sentence.slice(0, 160));
    }
  }

  const contextNumbers = new Set(numbersIn(context));
  const badNumbers = numbersIn(lecturePart)
    .filter((n) => !contextNumbers.has(n));

  const allowed = new Set(pagesGiven || []);
  const badCitations = allowed.size
    ? citedPages(lecturePart).filter((p) => !allowed.has(p))
    : [];

  return {
    checked,
    supported,
    ratio: checked ? supported / checked : 1,
    weak,
    badNumbers,
    badCitations,
    hasGeneralPart: cut >= 0,
  };
}

// "supported": matches the lecture. "partial": some of it
// could not be matched. "unsupported": most of it could
// not. "general": there was no lecture text to check.
function answerVerdict(support, hasContext, limits = {}) {
  const t = {...DEFAULTS, ...limits};
  if (!hasContext) return "general";
  if (support.ratio >= t.answerGood &&
      !support.badNumbers.length &&
      !support.badCitations.length) {
    return "supported";
  }
  if (support.ratio >= t.answerLow) return "partial";
  return "unsupported";
}

module.exports = {
  DEFAULTS,
  GENERAL_MARKER,
  sentencesOf,
  numbersIn,
  citedPages,
  answerSupport,
  answerVerdict,
};
