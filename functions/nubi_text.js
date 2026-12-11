"use strict";

//===================================================
// NUBi TEXT: reading files page by page, cutting the text
// into chunks, a small keyword index, and choosing the
// chunks that answer a question. No AI and no database
// here, so every rule can be tested on its own.
//===================================================

// Bump when chunking or the index changes: stored text
// made by an older version is then read again.
const TEXT_VERSION = 1;

const MAX_PAGES = 150;
const MAX_TEXT_CHARS = 400000;

// A page with less text than this is probably a picture
// or a scan, so it is a candidate for OCR.
const SCANNED_PAGE_CHARS = 40;

const CHUNK_TARGET = 900;
const CHUNK_MAX = 1300;

// Short slides are joined only up to this size, so one
// chunk does not mix too many different topics.
const CHUNK_MERGE = 600;

// Words that say nothing about the topic. Question words
// like "explain" are here too: they are not what the
// student wants to find.
const STOP = new Set((
  "a an and are as at be been being but by can could did do does doing " +
  "for from had has have having how i if in into is it its itself me my " +
  "no nor not of off on once only or other our out over own same so than " +
  "that the their them then there these they this those through to too " +
  "under until up very was we were what when where which while who whom " +
  "why will with would you your about above after again against all also " +
  "am any because before below between both during each few further here " +
  "just more most should some such shall may might must " +
  "explain describe define definition tell give list please mean means " +
  "meaning briefly simply detail details example examples nubi lecture " +
  "section slide page answer question"
).split(" "));

//---------------------------------------------------
// Words, stems and terms
//---------------------------------------------------

function words(text) {
  return String(text || "")
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .match(/[\p{L}\p{N}]+/gu) || [];
}

// A light English stemmer: "secretion", "secreted" and
// "secretes" all become "secret". Other scripts (Arabic,
// Hindi...) are kept as they are.
function stem(word) {
  let w = word;
  if (w.length <= 3 || /\d/.test(w)) return w;
  if (/[^a-z]/.test(w)) return w.slice(0, 12);

  if (w.endsWith("ies") && w.length > 4) {
    w = w.slice(0, -3) + "y";
  } else if (/(ss|us|is)$/.test(w)) {
    // "process", "mellitus", "synthesis": not plurals.
  } else if (/(ch|sh|x|z)es$/.test(w)) {
    w = w.slice(0, -2);
  } else if (w.endsWith("s")) {
    w = w.slice(0, -1);
  }

  if (w.length > 5 && w.endsWith("ing")) {
    w = w.slice(0, -3);
  } else if (w.length > 4 && w.endsWith("ed")) {
    w = w.slice(0, -2);
  }

  if (w.length > 5 && w.endsWith("ion")) {
    w = w.slice(0, -3);
  } else if (w.length > 5 && /(ic|al)$/.test(w)) {
    w = w.slice(0, -2);
  }

  if (w.length > 4 && w.endsWith("e")) w = w.slice(0, -1);

  return w.slice(0, 7);
}

// The words that carry meaning, stemmed, in order.
function terms(text) {
  const out = [];
  for (const w of words(text)) {
    if (STOP.has(w)) continue;
    if (w.length < 2 && !/\d/.test(w)) continue;
    out.push(stem(w));
  }
  return out;
}

function uniqueTerms(text) {
  return [...new Set(terms(text))];
}

//---------------------------------------------------
// Reading files page by page
//---------------------------------------------------

function cleanPage(text) {
  return String(text || "")
    .replace(/\r/g, "")
    .replace(/[ \t\f\v]+/g, " ")
    .replace(/ *\n */g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

// Splits long text without pages (Word, plain text) into
// parts of about 2,500 characters, at paragraph breaks.
function splitIntoParts(text) {
  const paragraphs = cleanPage(text).split(/\n{2,}/);
  const parts = [];
  let current = "";
  for (const p of paragraphs) {
    if (current && (current.length + p.length) > 2500) {
      parts.push(current);
      current = "";
    }
    current = current ? `${current}\n\n${p}` : p;
  }
  if (current) parts.push(current);
  return parts.map((text, i) => ({n: i + 1, text}));
}

function unescapeXml(text) {
  return text
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, "\"")
    .replace(/&apos;/g, "'");
}

async function pdfPages(buffer) {
  const parsePdf = require("pdf-parse");
  const pages = [];

  // pdf-parse reads pages one after another; keeping each
  // page's text separately is what gives "[p.4]" later.
  // It is given its own copy of the bytes: Node keeps small
  // files inside a shared memory block, and the PDF reader
  // would otherwise read past the file into other data.
  const result = await parsePdf(new Uint8Array(buffer), {
    max: MAX_PAGES,
    pagerender: async (page) => {
      const content = await page.getTextContent({
        normalizeWhitespace: false,
        disableCombineTextItems: false,
      });
      let text = "";
      let lastY;
      for (const item of content.items) {
        const y = item.transform ? item.transform[5] : lastY;
        text += (lastY === undefined || y === lastY) ? item.str : `\n${item.str}`;
        lastY = y;
      }
      pages.push(cleanPage(text));
      return text;
    },
  });

  return {
    pageCount: result.numpages || pages.length,
    pages: pages.map((text, i) => ({n: i + 1, text})),
    pagesAreParts: false,
  };
}

async function pptxPages(buffer) {
  const JSZip = require("jszip");
  const zip = await JSZip.loadAsync(buffer);
  const slides = Object.keys(zip.files)
    .map((name) => ({name, m: /^ppt\/slides\/slide(\d+)\.xml$/.exec(name)}))
    .filter((s) => s.m)
    .sort((a, b) => Number(a.m[1]) - Number(b.m[1]))
    .slice(0, MAX_PAGES);

  const pages = [];
  for (const slide of slides) {
    const xml = await zip.files[slide.name].async("string");
    // One line per paragraph, so slide titles stay apart.
    const text = xml
      .split(/<\/a:p>/)
      .map((p) => [...p.matchAll(/<a:t>([\s\S]*?)<\/a:t>/g)]
        .map((m) => unescapeXml(m[1])).join(""))
      .filter(Boolean)
      .join("\n");
    pages.push({n: pages.length + 1, text: cleanPage(text)});
  }
  return {pageCount: slides.length, pages, pagesAreParts: false};
}

const DOCUMENT_TYPES = Object.freeze({
  pdf: "application/pdf",
  docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  txt: "text/plain",
});

const IMAGE_TYPES = Object.freeze({
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  png: "image/png",
  webp: "image/webp",
});

function extensionOf(filename) {
  const parts = String(filename || "").toLowerCase().split(".");
  return parts.length > 1 ? parts.pop() : "";
}

// Text of every page (or slide, or part). Throws a short
// message the student can understand when the file is
// not what its name says.
async function extractPages(filename, buffer) {
  const ext = extensionOf(filename);
  if (ext === "pdf") {
    if (buffer.subarray(0, 5).toString() !== "%PDF-") {
      throw new Error("This is not a real PDF file.");
    }
    return pdfPages(buffer);
  }
  if (ext === "pptx") return pptxPages(buffer);
  if (ext === "docx") {
    const mammoth = require("mammoth");
    const result = await mammoth.extractRawText({buffer});
    const pages = splitIntoParts(result.value || "");
    return {pageCount: pages.length, pages, pagesAreParts: true};
  }
  if (ext === "txt") {
    const pages = splitIntoParts(buffer.toString("utf8"));
    return {pageCount: pages.length, pages, pagesAreParts: true};
  }
  throw new Error("Supported files: PDF, Word (DOCX), PowerPoint (PPTX), TXT.");
}

// Pages that look like pictures or scans.
function scannedPages(pages) {
  return pages
    .filter((p) => p.text.replace(/\s/g, "").length < SCANNED_PAGE_CHARS)
    .map((p) => p.n);
}

function totalChars(pages) {
  return pages.reduce((sum, p) => sum + p.text.length, 0);
}

//---------------------------------------------------
// Chunks
//---------------------------------------------------

// A short first line without a full stop is treated as
// the page or slide title.
function headingOf(text) {
  const first = String(text || "").split("\n")[0].trim();
  if (first.length >= 3 && first.length <= 80 && !/[.:;,]$/.test(first)) {
    return first;
  }
  return "";
}

// Cuts one page into pieces of at most CHUNK_MAX
// characters, at paragraph, line or sentence breaks.
function splitPage(text) {
  if (text.length <= CHUNK_MAX) return [text];
  const pieces = [];
  let rest = text;
  while (rest.length > CHUNK_MAX) {
    const window = rest.slice(0, CHUNK_MAX);
    let cut = Math.max(
      window.lastIndexOf("\n\n"),
      window.lastIndexOf("\n"),
    );
    if (cut < CHUNK_TARGET * 0.5) {
      const sentence = Math.max(
        window.lastIndexOf(". "),
        window.lastIndexOf("? "),
        window.lastIndexOf("! "),
      );
      cut = sentence > CHUNK_TARGET * 0.5 ? sentence + 1 : -1;
    }
    if (cut < CHUNK_TARGET * 0.5) {
      const space = window.lastIndexOf(" ");
      cut = space > CHUNK_TARGET * 0.5 ? space : CHUNK_MAX;
    }
    pieces.push(rest.slice(0, cut).trim());
    rest = rest.slice(cut).trim();
  }
  if (rest) pieces.push(rest);
  return pieces.filter(Boolean);
}

// Chunks keep the page numbers they came from. Short
// pages (slides) are joined until a chunk is big enough;
// long pages are cut into several chunks.
function chunkPages(pages) {
  const chunks = [];
  let open = null;

  const close = () => {
    if (open && open.text.trim()) chunks.push(open);
    open = null;
  };

  for (const page of pages) {
    const text = cleanPage(page.text);
    if (!text) continue;
    const heading = headingOf(text);
    const pieces = splitPage(text);

    for (const piece of pieces) {
      if (open && open.text.length + piece.length + 2 <= CHUNK_MERGE) {
        open.text += `\n\n${piece}`;
        open.pageEnd = page.n;
        continue;
      }
      close();
      open = {text: piece, pageStart: page.n, pageEnd: page.n, heading};
    }
    if (open && open.text.length >= CHUNK_TARGET * 0.6) close();
  }
  close();

  return chunks.map((c, i) => ({...c, i}));
}

//---------------------------------------------------
// Keyword index (BM25)
//---------------------------------------------------

// Stored per chunk as "term:count term:count ...".
function indexEntry(chunk) {
  const counts = new Map();
  for (const t of terms(`${chunk.heading || ""}\n${chunk.text}`)) {
    counts.set(t, (counts.get(t) || 0) + 1);
  }
  const length = [...counts.values()].reduce((a, b) => a + b, 0);
  return {
    i: chunk.i,
    ps: chunk.pageStart,
    pe: chunk.pageEnd,
    n: length,
    c: chunk.text.length,
    k: [...counts.entries()].map(([t, n]) => `${t}:${n}`).join(" "),
  };
}

function parseIndex(index) {
  return (index || []).map((e) => {
    const tf = new Map();
    for (const pair of String(e.k || "").split(" ")) {
      if (!pair) continue;
      const cut = pair.lastIndexOf(":");
      tf.set(pair.slice(0, cut), Number(pair.slice(cut + 1)) || 1);
    }
    return {i: e.i, ps: e.ps, pe: e.pe, n: e.n || 1, c: e.c || 0, tf};
  });
}

// Scores every chunk for the query terms. Terms in many
// chunks count less (BM25). `weights` lets older words
// from the conversation count half.
function scoreChunks(parsed, queryWeights, options = {}) {
  const N = parsed.length;
  if (!N) return [];
  const avg = parsed.reduce((a, e) => a + e.n, 0) / N;
  const df = new Map();
  for (const term of queryWeights.keys()) {
    let count = 0;
    for (const e of parsed) if (e.tf.has(term)) count++;
    df.set(term, count);
  }

  const k1 = 1.2;
  const b = 0.75;
  const pages = options.pages;

  return parsed.map((e) => {
    let score = 0;
    for (const [term, weight] of queryWeights) {
      const tf = e.tf.get(term);
      if (!tf) continue;
      const d = df.get(term);
      const idf = Math.log(1 + (N - d + 0.5) / (d + 0.5));
      score += weight * idf * (tf * (k1 + 1)) /
        (tf + k1 * (1 - b + b * e.n / avg));
    }
    if (score > 0 && pages && e.pe >= pages[0] && e.ps <= pages[1]) {
      score *= 1.3;
    }
    return {i: e.i, score, ps: e.ps, pe: e.pe, c: e.c};
  });
}

function queryWeights(question, extra = []) {
  const weights = new Map();
  for (const t of terms(question)) weights.set(t, 1);
  for (const text of extra) {
    for (const t of terms(text)) {
      if (!weights.has(t)) weights.set(t, 0.5);
    }
  }
  return weights;
}

//---------------------------------------------------
// How big a question is
//---------------------------------------------------

// Level 1: a definition. Level 2: an explanation or a
// comparison. Level 3: a whole mechanism or pathway.
// Level 4 is never chosen here: it is the second try
// when an answer could not be matched to the lecture.
const LEVELS = Object.freeze({
  1: {chunks: 2, chars: 1800, history: 2, output: 450, effort: "low", words: 120},
  2: {chunks: 4, chars: 4200, history: 4, output: 900, effort: "low", words: 250},
  3: {chunks: 7, chars: 8000, history: 4, output: 1600, effort: "medium", words: 500},
  4: {chunks: 10, chars: 12000, history: 4, output: 2000, effort: "medium", words: 600},
});

const LEVEL3 = new RegExp(
  "\\b(mechanism|pathophysiolog|pathogenesis|pathway|cascade|biosynthesis|" +
  "synthesis|step[- ]by[- ]step|entire|whole process|in detail|detailed|" +
  "regulation of|feedback|metabolism of)",
  "i",
);

const LEVEL2 = new RegExp(
  "\\b(compare|comparison|differen|distinguish|versus|vs\\b|contrast|" +
  "explain|describe|why|how does|how do|how is|how are|relationship|" +
  "classif|types of|causes of|functions of|roles? of|effects? of|" +
  "features of|summar|outline)",
  "i",
);

function questionLevel(question) {
  const n = words(question).length;
  if (LEVEL3.test(question) || n > 35) return 3;
  if (LEVEL2.test(question) || n > 14) return 2;
  return 1;
}

// The answer chips under each NUBi reply.
const STYLES = Object.freeze({
  more: {level: (l) => Math.min(3, Math.max(2, l + 1)),
    say: "Explain your last answer in more depth, adding what was missing."},
  example: {level: () => 2,
    say: "Give one clear example that fits the lecture and explain it briefly."},
  steps: {level: () => 3,
    say: "Explain it step by step with numbered steps."},
  simpler: {level: () => 1,
    say: "Explain it again more simply, in plain words, in about 100 words."},
  compare: {level: () => 2,
    say: "Compare it with the concept the student names. A short table is fine."},
});

function levelFor(question, style) {
  const base = questionLevel(question);
  const s = STYLES[style];
  return s ? s.level(base) : base;
}

// Short questions and questions with "it", "this", "they"
// lean on what was said before.
function isFollowUp(question) {
  const n = words(question).length;
  return n <= 6 ||
    /\b(it|this|that|these|those|they|them|its|their|again|more|why)\b/i
      .test(question);
}

//---------------------------------------------------
// Choosing the context for a question
//---------------------------------------------------

// The best chunks for this level, plus the chunks next to
// the best one when the level needs more surroundings.
// Weak matches (under a quarter of the best score) are
// left out so unrelated parts of the lecture never go in.
function pickChunks(scored, level, options = {}) {
  const plan = LEVELS[level] || LEVELS[1];
  const byIndex = new Map(scored.map((s) => [s.i, s]));
  const ranked = scored.filter((s) => s.score > 0)
    .sort((a, b) => b.score - a.score);

  let chosen = [];
  if (ranked.length) {
    const floor = ranked[0].score * 0.25;
    chosen = ranked.filter((s) => s.score >= floor).slice(0, plan.chunks);
    if (level >= 2) {
      const top = ranked[0].i;
      for (const near of [top + 1, top - 1]) {
        if (byIndex.has(near) && !chosen.some((c) => c.i === near)) {
          chosen.push({...byIndex.get(near), neighbour: true});
        }
      }
    }
  } else if (options.pages) {
    // "Explain this section" has no keywords: use the
    // section's own pages.
    chosen = scored
      .filter((s) => s.pe >= options.pages[0] && s.ps <= options.pages[1])
      .slice(0, plan.chunks);
  }

  // Keep within the character budget, best first.
  const kept = [];
  let chars = 0;
  for (const c of chosen) {
    if (kept.length && chars + c.c > plan.chars) continue;
    kept.push(c);
    chars += c.c;
  }
  return kept.sort((a, b) => a.i - b.i).map((c) => c.i);
}

function pageLabel(chunk, parts) {
  const word = parts ? "part" : "p.";
  const sep = parts ? " " : "";
  return chunk.pageStart === chunk.pageEnd
    ? `[${word}${sep}${chunk.pageStart}]`
    : `[${word}${sep}${chunk.pageStart}-${chunk.pageEnd}]`;
}

function contextText(chunks, parts) {
  return chunks.map((c) => `${pageLabel(c, parts)} ${c.text}`).join("\n\n");
}

// For the outline: the whole lecture when it is short,
// otherwise the start of every chunk so every part of the
// lecture is still seen.
function outlineText(chunks, parts, budget = 60000) {
  const full = contextText(chunks, parts);
  if (full.length <= budget) return full;
  const each = Math.max(200, Math.floor(budget / chunks.length) - 12);
  return chunks
    .map((c) => `${pageLabel(c, parts)} ${c.text.slice(0, each)}`)
    .join("\n\n")
    .slice(0, budget);
}

// Spread-out chunks for making questions or cards. `seed`
// moves the starting point so a new set covers other parts
// of the lecture. Works on whole chunks or on index
// entries (i, ps, pe, c), so only the chosen chunks need
// to be read from the database.
function studyChunks(chunks, options = {}) {
  const pages = options.pages;
  const start = (c) => c.pageStart !== undefined ? c.pageStart : c.ps;
  const end = (c) => c.pageEnd !== undefined ? c.pageEnd : c.pe;
  const size = (c) => typeof c.text === "string" ? c.text.length : (c.c || 0);
  let pool = pages
    ? chunks.filter((c) => end(c) >= pages[0] && start(c) <= pages[1])
    : chunks.slice();
  if (!pool.length) pool = chunks.slice();
  const exclude = new Set(options.exclude || []);
  const unused = pool.filter((c) => !exclude.has(c.i));
  if (unused.length >= 2) pool = unused;
  const rich = pool.filter((c) => size(c) >= 200);
  if (rich.length >= Math.min(3, pool.length)) pool = rich;

  const count = Number(options.count) || 5;
  const maxChars = Number(options.maxChars) || 8000;
  const seed = Math.abs(Number(options.seed) || 0);
  const want = Math.min(pool.length, Math.max(2, Math.ceil(count * 1.2)), 12);
  const first = pool.length ? (seed * 5) % pool.length : 0;
  const rotated = pool.slice(first).concat(pool.slice(0, first));
  const step = rotated.length / want;

  const picked = [];
  let chars = 0;
  for (let k = 0; k < want; k++) {
    const c = rotated[Math.floor(k * step)];
    if (!c || picked.includes(c)) continue;
    if (picked.length && chars + size(c) > maxChars) break;
    picked.push(c);
    chars += size(c);
  }
  return picked.sort((a, b) => a.i - b.i);
}

module.exports = {
  TEXT_VERSION,
  MAX_PAGES,
  MAX_TEXT_CHARS,
  LEVELS,
  STYLES,
  DOCUMENT_TYPES,
  IMAGE_TYPES,
  words,
  stem,
  terms,
  uniqueTerms,
  cleanPage,
  extensionOf,
  extractPages,
  splitIntoParts,
  scannedPages,
  totalChars,
  chunkPages,
  indexEntry,
  parseIndex,
  scoreChunks,
  queryWeights,
  questionLevel,
  levelFor,
  isFollowUp,
  pickChunks,
  pageLabel,
  contextText,
  outlineText,
  studyChunks,
};
