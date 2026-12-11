"use strict";

//===================================================
// NUBi CHECKS: comparing what the AI wrote with the
// student's own lecture. Everything here is plain rules
// (no AI), so it is cheap, fast and gives the same result
// every time. A second AI call is made only where these
// rules say an item is weak (see nubi_learning.js).
//===================================================

const T = require("./nubi_text");

// Where an answer starts to use general knowledge
// (the tutor is told to write this line).
const GENERAL_MARKER = /not in your lecture/i;

const DEFAULTS = Object.freeze({
  sentenceOverlap: 0.5, // a sentence is backed when half its terms are in the lecture
  answerGood: 0.6, // share of backed sentences for "supported"
  answerLow: 0.35, // below this the answer is tried again
  quoteMatch: 0.9, // a quote must match the lecture almost word for word
  optionSupport: 0.6, // share of the right option's own words found in the quote
  duplicate: 0.7, // questions this similar count as the same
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

//---------------------------------------------------
// Tutor answers
//---------------------------------------------------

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

//---------------------------------------------------
// Quotes
//---------------------------------------------------

// 1 when the quote is in the text word for word; otherwise
// the best share of the quote's words found together in a
// window of the same length.
function quoteScore(quote, text) {
  const q = T.words(quote);
  if (q.length < 4) return 0;
  const tokens = T.words(text);
  if (` ${tokens.join(" ")} `.includes(` ${q.join(" ")} `)) return 1;

  const need = new Map();
  for (const w of q) need.set(w, (need.get(w) || 0) + 1);
  const window = new Map();
  let best = 0;
  for (let i = 0; i < tokens.length; i++) {
    window.set(tokens[i], (window.get(tokens[i]) || 0) + 1);
    if (i >= q.length) {
      const old = tokens[i - q.length];
      window.set(old, window.get(old) - 1);
    }
    if (i >= q.length - 1) {
      let hit = 0;
      for (const [w, c] of need) hit += Math.min(c, window.get(w) || 0);
      if (hit / q.length > best) best = hit / q.length;
    }
  }
  return best;
}

// The chunk that holds the quote, if any.
function findQuote(quote, chunks, limits = {}) {
  const t = {...DEFAULTS, ...limits};
  let best = {score: 0, chunk: null};
  for (const chunk of chunks) {
    const score = quoteScore(quote, chunk.text);
    if (score > best.score) best = {score, chunk};
    if (score === 1) break;
  }
  return best.score >= t.quoteMatch ? best : {score: best.score, chunk: null};
}

//---------------------------------------------------
// Duplicates
//---------------------------------------------------

function similarity(a, b) {
  const x = new Set(T.terms(a));
  const y = new Set(T.terms(b));
  if (!x.size || !y.size) return 0;
  let both = 0;
  for (const t of x) if (y.has(t)) both++;
  return both / (x.size + y.size - both);
}

function isDuplicate(text, others, limits = {}) {
  const t = {...DEFAULTS, ...limits};
  const mine = String(text || "").toLowerCase().trim();
  return others.some((o) => {
    const other = String(o || "").toLowerCase().trim();
    return other === mine || similarity(mine, other) >= t.duplicate;
  });
}

//---------------------------------------------------
// MCQs
//---------------------------------------------------

// The words that make one option different from the
// other three ("alpha" in "Alpha cells" when the others
// are "Beta cells", "Delta cells"...).
function distinctive(options, index) {
  const others = new Set(options.filter((_, i) => i !== index).flatMap((o) => T.terms(o)));
  return T.uniqueTerms(options[index]).filter((t) => !others.has(t));
}

const BANNED_OPTION = /\b(all|none|both|neither) of (the )?(above|these|them)\b|\b(a|b|c|d) and (a|b|c|d)\b|\bboth\b.*\band\b/i;

function text(value, max) {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

// Checks each question against the lecture chunks it was
// made from. Returns the questions that pass (with the
// page they come from, and "strong" or "weak" support)
// and the reason each other one was dropped.
function checkMcqs(items, chunks, previous = [], limits = {}) {
  const t = {...DEFAULTS, ...limits};
  const kept = [];
  const rejected = [];
  const reject = (item, reason) => rejected.push({
    question: text(item && item.question, 120),
    reason,
  });

  for (const item of Array.isArray(items) ? items : []) {
    if (!item || typeof item !== "object") {
      reject(item, "not an object");
      continue;
    }
    const question = text(item.question, 350);
    const options = Array.isArray(item.options)
      ? item.options.map((o) => text(o, 200))
      : [];
    const correctIndex = Number(item.correctIndex);
    const explanation = text(item.explanation, 450);
    const quote = text(item.sourceQuote, 400);

    if (question.length < 10) {
      reject(item, "question missing");
      continue;
    }
    if (options.length !== 4 || options.some((o) => !o)) {
      reject(item, "needs 4 options");
      continue;
    }
    const normal = options.map((o) => o.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim());
    if (new Set(normal).size !== 4) {
      reject(item, "options repeat");
      continue;
    }
    if (options.some((o) => BANNED_OPTION.test(o))) {
      reject(item, "combined option");
      continue;
    }
    if (!Number.isInteger(correctIndex) || correctIndex < 0 || correctIndex > 3) {
      reject(item, "no single correct answer");
      continue;
    }
    if (explanation.length < 15) {
      reject(item, "explanation missing");
      continue;
    }
    if (isDuplicate(question, [...kept.map((k) => k.question), ...previous], t)) {
      reject(item, "duplicate");
      continue;
    }

    const found = findQuote(quote, chunks, t);
    if (!found.chunk) {
      reject(item, "quote not in lecture");
      continue;
    }
    // The right option's own words must be in the quoted
    // sentence (or at least in the same part of the lecture).
    const quoteTerms = new Set(T.terms(quote));
    const chunkTerms = new Set(T.terms(found.chunk.text));
    const own = distinctive(options, correctIndex);
    const ownTerms = own.length ? own : T.uniqueTerms(options[correctIndex]);
    const inQuote = overlap(ownTerms, quoteTerms);
    const inChunk = overlap(ownTerms, chunkTerms);
    if (inQuote < t.optionSupport && inChunk < t.optionSupport) {
      reject(item, "answer not backed by lecture");
      continue;
    }
    // A wrong option the quote also backs could make two
    // answers defensible: that question gets the AI check.
    const rival = options.some((o, i) => {
      if (i === correctIndex) return false;
      const words = distinctive(options, i);
      return words.length > 0 && overlap(words, quoteTerms) === 1;
    });
    const explanationSupport = overlap(T.uniqueTerms(explanation), chunkTerms);
    if (explanationSupport < 0.4) {
      reject(item, "explanation not backed by lecture");
      continue;
    }

    kept.push({
      question,
      options,
      correctIndex,
      explanation,
      topic: text(item.topic, 100),
      sourceQuote: quote,
      page: found.chunk.pageStart,
      pageEnd: found.chunk.pageEnd,
      strength: found.score === 1 && inQuote >= t.optionSupport && !rival ? "strong" : "weak",
    });
  }

  return {kept, rejected};
}

//---------------------------------------------------
// Flashcards
//---------------------------------------------------

const CARD_TYPES = new Set(["basic", "cloze", "clinical"]);

function checkFlashcards(items, chunks, previous = [], limits = {}) {
  const t = {...DEFAULTS, ...limits};
  const kept = [];
  const rejected = [];
  const reject = (item, reason) => rejected.push({
    front: text(item && item.front, 120),
    reason,
  });

  for (const item of Array.isArray(items) ? items : []) {
    if (!item || typeof item !== "object") {
      reject(item, "not an object");
      continue;
    }
    const front = text(item.front, 250);
    const back = text(item.back, 350);
    let type = text(item.type, 20).toLowerCase();
    const quote = text(item.sourceQuote, 400);

    if (front.length < 8) {
      reject(item, "front missing");
      continue;
    }
    if (!back) {
      reject(item, "back missing");
      continue;
    }
    if (!CARD_TYPES.has(type)) type = "basic";
    if (type === "cloze" && !/_{3,}|\.\.\./.test(front)) type = "basic";
    if (isDuplicate(front, [...kept.map((k) => k.front), ...previous], t)) {
      reject(item, "duplicate");
      continue;
    }
    const found = findQuote(quote, chunks, t);
    if (!found.chunk) {
      reject(item, "quote not in lecture");
      continue;
    }
    const near = new Set(T.terms(`${quote}\n${found.chunk.text}`));
    const backTerms = T.uniqueTerms(back);
    if (!backTerms.length || overlap(backTerms, near) < 0.6) {
      reject(item, "answer not backed by lecture");
      continue;
    }
    kept.push({front, back, type, page: found.chunk.pageStart});
  }

  return {kept, rejected};
}

module.exports = {
  DEFAULTS,
  GENERAL_MARKER,
  sentencesOf,
  numbersIn,
  citedPages,
  answerSupport,
  answerVerdict,
  quoteScore,
  findQuote,
  similarity,
  isDuplicate,
  distinctive,
  checkMcqs,
  checkFlashcards,
};
