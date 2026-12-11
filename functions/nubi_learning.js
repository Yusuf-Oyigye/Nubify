
"use strict";

//===================================================
// NUBi LEARNING
//
// 1. The app puts the original file in Firebase Storage
//    (students/{uid}/documents|images/{fingerprint}/...).
// 2. nubiProcessSource reads it once: typed page text,
//    chunks with page numbers, a keyword index and a short
//    outline. Text is kept in nubiDocText/{fingerprint};
//    the original stays in Storage. Photos are only saved;
//    NUBi looks at one when the student taps "Describe
//    picture" (Groq picture model).
// 3. nubiAsk finds the few chunks that answer a question,
//    sends only those to GPT-OSS 20B, and checks the answer
//    against them.
// 4. MCQs and flashcards (3, 5 or 10) are made only when
//    the student asks, and each one must quote the lecture.
//===================================================

const {onCall, HttpsError} =
  require("firebase-functions/v2/https");

const C = require("./nubi_core");
const T = require("./nubi_text");
const V = require("./nubi_verify");

const {
  db, now, userId, sourceRef,
  callableOptions, stringValue,
  hash, generateText, generateJson,
  grantXp, XP,
} = C;

// Bump when the prompts change: answers saved with older
// prompts are then not reused.
const PROMPT_VERSION = 1;

const MAX_DOCUMENT_BYTES = 20 * 1024 * 1024;
const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
const MAX_VISION_BYTES = 3 * 1024 * 1024;
const ANSWER_CACHE_DAYS = 30;
const PROCESSING_LEASE_MS = 9 * 60 * 1000;
const SET_SIZES = [3, 5, 10];

function fail(message) {
  throw new HttpsError(
    "failed-precondition",
    message,
  );
}

function invalid(message) {
  throw new HttpsError("invalid-argument", message);
}

function clip(text, max) {
  const s = String(text || "").trim();
  return s.length > max ? `${s.slice(0, max - 1)}…` : s;
}

function millis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === "function") return value.toMillis();
  return Number(value) || 0;
}

function bucket() {
  return C.admin.storage().bucket();
}

function storagePath(uid, kind, id, ext) {
  return kind === "image"
    ? `students/${uid}/images/${id}/original.${ext}`
    : `students/${uid}/documents/${id}/original.${ext}`;
}

// New lecture files / photos a student may add per day
// (admin page; 3 each unless changed).
function uploadLimit(config, photo) {
  const value = Number(photo ? config.dailyPhotoUploads : config.dailyFileUploads);
  return Number.isFinite(value) && value > 0 ? value : 3;
}

function titleOf(filename) {
  const base = String(filename || "").replace(/\.[a-z0-9]+$/i, "")
    .replace(/[_]+/g, " ").trim();
  return clip(base || "Lecture", 120);
}

async function requireSource(uid, sourceId) {
  const ref = sourceRef(uid, sourceId);
  const snap = await ref.get();

  if (!snap.exists ||
      snap.data().status !== "ready") {
    fail("Lecture not found or not ready.");
  }
  return {ref, data: snap.data()};
}

function sectionAt(source, index) {
  const sections = source.sections || [];
  return Number.isInteger(index) && index >= 0 && index < sections.length
    ? sections[index]
    : null;
}

function sectionOf(source, index) {
  const section = sectionAt(source, index);
  if (!section) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid lesson section.",
    );
  }
  return section;
}

function sectionPages(section) {
  if (!section) return null;
  const start = Number(section.pageStart) || 0;
  const end = Number(section.pageEnd) || start;
  return start > 0 ? [start, Math.max(start, end)] : null;
}

//===================================================
// STORED LECTURE TEXT (nubiDocText/{fingerprint})
//
// Shared by fingerprint: a student can only link to it by
// uploading the very same file to their own folder, so
// nobody can reach text of a file they do not have.
//===================================================

function textRef(sha) {
  return db.doc(`nubiDocText/${sha}`);
}

function chunkRef(sha, i) {
  return textRef(sha).collection("chunks").doc(String(i).padStart(4, "0"));
}

// Lecture text never changes for a fingerprint, so it is
// kept in memory between requests on the same server.
const textMemory = new Map();

async function loadText(sha) {
  const snap = await textRef(sha).get();
  if (!snap.exists || snap.data().status !== "ready") {
    fail("This lecture's text is missing. Please add the file again.");
  }
  const data = snap.data();
  const key = `${sha}:${data.rev || 0}`;
  let entry = textMemory.get(key);
  if (!entry) {
    entry = {data, parsed: T.parseIndex(data.index), chunks: new Map()};
    if (textMemory.size >= 40) textMemory.delete(textMemory.keys().next().value);
    textMemory.set(key, entry);
  }
  return entry;
}

async function chunksOf(sha, entry, indexes) {
  const missing = indexes.filter((i) => !entry.chunks.has(i));
  if (missing.length) {
    const snaps = await db.getAll(...missing.map((i) => chunkRef(sha, i)));
    for (const s of snaps) {
      if (s.exists) entry.chunks.set(s.data().i, s.data());
    }
  }
  return indexes.map((i) => entry.chunks.get(i)).filter(Boolean);
}

async function writeText(sha, doc, chunks) {
  let batch = db.batch();
  let writes = 0;
  for (const c of chunks) {
    batch.set(chunkRef(sha, c.i), {
      i: c.i,
      text: c.text,
      pageStart: c.pageStart,
      pageEnd: c.pageEnd,
      heading: c.heading || "",
    });
    if (++writes === 400) {
      await batch.commit();
      batch = db.batch();
      writes = 0;
    }
  }
  // Merge: other students who uploaded the same file stay owners.
  batch.set(textRef(sha), doc, {merge: true});
  await batch.commit();
}

//===================================================
// READING A NEW FILE
//===================================================

const OUTLINE_SCHEMA = {
  name: "outline",
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["subject", "sections"],
    properties: {
      subject: {type: "string"},
      sections: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["title", "brief", "pageStart", "pageEnd"],
          properties: {
            title: {type: "string"},
            brief: {type: "string"},
            pageStart: {type: "integer"},
            pageEnd: {type: "integer"},
          },
        },
      },
    },
  },
};

function firstSentences(text, max = 420) {
  const sentences = V.sentencesOf(text);
  let out = "";
  for (const s of sentences) {
    if (out && out.length + s.length > max) break;
    out = out ? `${out} ${s}` : s;
  }
  return clip(out || text, max);
}

// An outline made without AI: groups of chunks, named by
// their first slide title. Used for short files and
// whenever the AI outline is not available.
function simpleOutline(title, kind, chunks, fewText) {
  if (kind === "image") {
    return {
      subject: title,
      sections: [{
        id: 0,
        title: "Photo",
        brief: fewText
          ? "This photo has little or no text. Use Describe picture to let NUBi look at it."
          : firstSentences(chunks.map((c) => c.text).join("\n"), 1500),
        pageStart: 1,
        pageEnd: 1,
      }],
    };
  }
  const size = Math.max(1, Math.ceil(chunks.length / 12));
  const sections = [];
  for (let k = 0; k < chunks.length; k += size) {
    const group = chunks.slice(k, k + size);
    const heading = group.map((c) => c.heading).find(Boolean);
    sections.push({
      id: sections.length,
      title: clip(heading || `Part ${sections.length + 1}`, 120),
      brief: firstSentences(group.map((c) => c.text).join("\n")),
      pageStart: group[0].pageStart,
      pageEnd: group[group.length - 1].pageEnd,
    });
  }
  return {subject: title, sections};
}

// The lesson outline shown in the tutor (section titles
// and short briefs). Briefs the lecture does not back are
// replaced with the lecture's own first sentences.
async function makeOutline(uid, sha, title, kind, chunks, read) {
  const total = chunks.reduce((sum, c) => sum + c.text.length, 0);
  const fewText = total < 30;
  if (kind === "image" || total < 600) {
    return simpleOutline(title, kind, chunks, fewText);
  }

  let data;
  try {
    data = await generateJson(
      {uid, feature: "import", sourceId: sha},
      `Make a study outline of this lecture.
Return JSON {"subject":string,"sections":[{"title":string,"brief":string,"pageStart":int,"pageEnd":int}]}.
- 3 to 12 sections in lecture order; pageStart and pageEnd are the page numbers in brackets.
- title: the lecture's own heading for that part.
- brief: 2 to 4 sentences using only the lecture's facts and terms.
LECTURE (${read.pageCount} ${read.pagesAreParts ? "parts" : "pages"}):
${T.outlineText(chunks, read.pagesAreParts)}`,
      3000,
      {schema: OUTLINE_SCHEMA},
    );
  } catch (error) {
    // Reading the file does not depend on the outline.
    console.warn("NUBi outline skipped", error.code || error.message);
    return simpleOutline(title, kind, chunks, fewText);
  }

  const last = read.pageCount || chunks[chunks.length - 1].pageEnd;
  const sections = (Array.isArray(data.sections) ? data.sections : [])
    .slice(0, 12)
    .map((s) => {
      const start = Math.min(Math.max(1, Number(s.pageStart) || 1), last);
      const end = Math.min(Math.max(start, Number(s.pageEnd) || start), last);
      const ownText = read.pages
        .filter((p) => p.n >= start && p.n <= end)
        .map((p) => p.text)
        .join("\n");
      let brief = stringValue(s.brief, 1800);
      const support = V.answerSupport(brief, ownText, []);
      if (!brief || !ownText.trim() || support.ratio < 0.5) {
        // Skip a first line that is only the slide title.
        brief = firstSentences(ownText.replace(/^[^\n.]{3,80}\n/, ""));
      }
      return {
        title: stringValue(s.title, 120),
        brief,
        pageStart: start,
        pageEnd: end,
      };
    })
    .filter((s) => s.title && s.brief)
    .map((s, id) => ({id, ...s}));

  if (!sections.length) return simpleOutline(title, kind, chunks, fewText);
  return {subject: stringValue(data.subject, 120) || title, sections};
}

// Only typed text is read. Pages that are pictures (scans,
// photos of slides) are skipped; a PDF that is all
// pictures is refused with a clear message.
async function readDocument(filename, buffer) {
  let read;
  try {
    read = await T.extractPages(filename, buffer);
  } catch (error) {
    fail(error.message || "This file could not be read.");
  }
  if (read.pageCount > T.MAX_PAGES) {
    fail(`Files can have up to ${T.MAX_PAGES} pages or slides.`);
  }

  const chars = T.totalChars(read.pages);
  if (chars < 80) {
    const allPictures = T.extensionOf(filename) === "pdf" &&
      T.scannedPages(read.pages).length === read.pages.length;
    fail(allPictures
      ? "This PDF is scanned (pictures of pages). NUBi can only read PDFs with typed text."
      : "This file has almost no text NUBi can read.");
  }
  if (chars > T.MAX_TEXT_CHARS) {
    fail("This file has more text than NUBi can study at once. Please split it into smaller files.");
  }
  return {...read, method: "text"};
}

// A photo is only saved here. NUBi looks at it later, when
// the student taps "Describe picture" (nubiDescribeImage).
function readImage() {
  return {
    pageCount: 1,
    pages: [{n: 1, text: ""}],
    pagesAreParts: false,
    method: "none",
  };
}

async function processFile(uid, sha, kind, filename, path) {
  const file = bucket().file(path);
  const [exists] = await file.exists();
  if (!exists) fail("Upload the file first, then try again.");
  const [meta] = await file.getMetadata();
  const size = Number(meta.size || 0);
  const max = kind === "image" ? MAX_IMAGE_BYTES : MAX_DOCUMENT_BYTES;
  if (!size || size > max) {
    fail(kind === "image" ? "Photos can be up to 10 MB." : "Files can be up to 20 MB.");
  }

  // The bytes must really be the file the fingerprint names.
  const [buffer] = await file.download();
  if (hash(buffer) !== sha) {
    fail("The uploaded file does not match. Please upload it again.");
  }

  const base = {
    fileSize: size,
    contentType: String(meta.contentType || ""),
    extractedTextReference: `nubiDocText/${sha}`,
  };

  // The same file was read before (by this student or
  // another): reuse the text, no second reading.
  const known = await textRef(sha).get();
  if (known.exists && known.data().status === "ready" &&
      known.data().version === T.TEXT_VERSION) {
    const data = known.data();
    await textRef(sha).set({owners: {[uid]: true}, lastUsedAt: now()}, {merge: true});
    return {reused: true, source: sourceFields(base, data)};
  }

  const read = kind === "image"
    ? readImage()
    : await readDocument(filename, buffer);

  const chunks = T.chunkPages(read.pages);
  const outline = await makeOutline(uid, sha, titleOf(filename), kind, chunks, read);
  const doc = {
    version: T.TEXT_VERSION,
    rev: Date.now(),
    status: "ready",
    kind,
    pageCount: read.pageCount,
    pagesAreParts: read.pagesAreParts === true,
    chunkCount: chunks.length,
    textChars: T.totalChars(read.pages),
    method: read.method,
    index: chunks.map(T.indexEntry),
    subject: outline.subject,
    sections: outline.sections,
    owners: {[uid]: true},
    createdAt: now(),
    lastUsedAt: now(),
  };
  await writeText(sha, doc, chunks);
  return {reused: false, source: sourceFields(base, doc)};
}

function sourceFields(base, text) {
  return {
    ...base,
    subject: text.subject || "",
    sections: text.sections || [],
    totalSections: (text.sections || []).length,
    numberOfPages: text.pageCount || 0,
    pagesAreParts: text.pagesAreParts === true,
    chunkCount: text.chunkCount || 0,
    extractionStatus: text.method || "text",
    fewText: (text.textChars || 0) < 30,
    textVersion: text.version || T.TEXT_VERSION,
    visualDescription: text.visualDescription || "",
  };
}

exports.nubiProcessSource = onCall(
  // Reading a big PDF needs memory, so fewer files share a server.
  {...callableOptions, timeoutSeconds: 540, memory: "2GiB", concurrency: 4},
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(request.data.sourceId, 64);
    const filename = stringValue(request.data.filename, 160);
    const kind = request.data.kind === "image" ? "image" : "document";

    if (!/^[a-f0-9]{64}$/.test(sourceId)) {
      invalid("Invalid file fingerprint.");
    }
    const ext = T.extensionOf(filename);
    const types = kind === "image" ? T.IMAGE_TYPES : T.DOCUMENT_TYPES;
    if (!types[ext]) {
      invalid(kind === "image"
        ? "Photos: JPG, PNG or WEBP."
        : "Supported files: PDF, Word (DOCX), PowerPoint (PPTX), TXT.");
    }

    const path = storagePath(uid, kind, sourceId, ext);
    const ref = sourceRef(uid, sourceId);

    // One reading at a time per file; a finished file is
    // never read again.
    // Daily upload limits from the admin page. Only files
    // new to this student count; "Try again" on a file that
    // could not be read does not count twice.
    const config = await C.aiConfig();
    const photo = kind === "image";
    const field = photo ? "photos" : "files";
    const allowed = uploadLimit(config, photo);
    const quotaRef = db.doc(`nubiQuotas/${uid}_${C.dayKey()}`);

    let start;
    try {
      start = await db.runTransaction(async (tx) => {
        const [snap, quota] = await Promise.all([tx.get(ref), tx.get(quotaRef)]);
        const old = snap.exists ? snap.data() : null;
        if (old && old.status === "ready") {
          return {existing: true, title: old.title};
        }
        if (old && old.processingStatus === "processing" &&
            Date.now() - millis(old.processingStartedAt) < PROCESSING_LEASE_MS) {
          throw new HttpsError(
            "aborted",
            "NUBi is still reading this file. Please wait a moment.",
          );
        }
        if (!old) {
          const used = Number((quota.data() || {})[field]) || 0;
          if (used >= allowed) {
            throw new HttpsError(
              "resource-exhausted",
              photo
                ? `You can add ${allowed} photo${allowed === 1 ? "" : "s"} a day. Please try again tomorrow.`
                : `You can add ${allowed} lecture file${allowed === 1 ? "" : "s"} a day. Please try again tomorrow.`,
              {reason: photo ? "dailyPhotos" : "dailyFiles", limit: allowed},
            );
          }
          tx.set(quotaRef, {[field]: used + 1, updatedAt: now()}, {merge: true});
        }
        writeStart(tx, old);
        return {existing: false};
      });
    } catch (error) {
      // Over the limit: the file just uploaded is not kept.
      if (error.details && /^daily/.test(error.details.reason || "")) {
        await bucket().file(path).delete().catch(() => {});
      }
      throw error;
    }

    function writeStart(tx, old) {
      tx.set(ref, {
        documentId: sourceId,
        studentUid: uid,
        kind,
        title: (old && old.title) || titleOf(filename),
        originalFileName: filename,
        storagePath: path,
        documentHash: sourceId,
        status: "processing",
        processingStatus: "processing",
        extractionStatus: "pending",
        processingError: "",
        processingStartedAt: C.admin.firestore.Timestamp.now(),
        ...(old ? {} : {uploadTimestamp: now(), createdAt: now()}),
      }, {merge: true});
    }

    if (start.existing) {
      return {sourceId, title: start.title, existing: true};
    }

    try {
      const result = await processFile(uid, sourceId, kind, filename, path);
      await ref.set({
        ...result.source,
        status: "ready",
        processingStatus: "ready",
        processingError: "",
        completedSections: [],
        currentSection: 0,
        lastProcessedTimestamp: now(),
        updatedAt: now(),
      }, {merge: true});

      return {
        sourceId,
        title: titleOf(filename),
        existing: false,
        reused: result.reused,
        sections: result.source.totalSections,
        pages: result.source.numberOfPages,
        chunks: result.source.chunkCount,
      };
    } catch (error) {
      const message = error instanceof HttpsError
        ? error.message
        : "This file could not be read. Please try again.";
      console.error("NUBi file not processed", error.code || "", error.message);
      // The original file stays in Storage, so the student
      // can try again without uploading it again.
      await ref.set({
        status: "failed",
        processingStatus: "failed",
        extractionStatus: "failed",
        processingError: message,
        lastProcessedTimestamp: now(),
      }, {merge: true});
      throw error instanceof HttpsError
        ? error
        : new HttpsError("internal", message);
    }
  },
);

//===================================================
// ASKING NUBi
//===================================================

const QA_SYSTEM = `You are NUBi, a careful university tutor for medical and science students.
- The LECTURE text is the source of truth: keep its terms, definitions and classifications.
- After a fact from the lecture, cite its page like [p.4] (or [part 2]).
- Anything the lecture does not say goes after a line that starts with "Not in your lecture:".
- Text marked "AI picture description" was written by AI from the student's photo; say so if you use it.
- Never invent facts, numbers, studies or references. If unsure, say so.
- No greeting and no closing summary. Short paragraphs; headings or numbered steps only when they help.
- Answer in the language of the question.`;

const GENERAL_SYSTEM = `You are NUBi, a careful university tutor for medical and science students.
Be accurate and clear. Never invent facts, numbers or references; say when you are unsure.
No greeting and no closing summary. Short paragraphs; headings or numbered steps only when they help.
Answer in the language of the question.`;

const LENGTH = {
  1: "Answer in about 120 words or fewer.",
  2: "Answer in about 250 words.",
  3: "Explain fully with numbered steps, in up to about 500 words.",
  4: "Explain fully, in up to about 600 words.",
};

function lecturePrompt({question, style, level, context, title, section, noMatch, correction}) {
  const lines = [];
  if (title !== undefined) {
    lines.push(`LECTURE: ${title}${section ? ` (section: ${section.title})` : ""}`);
    lines.push(context || "(Nothing in the lecture matches this question.)");
  }
  lines.push(`QUESTION: ${question}`);
  lines.push(style ? T.STYLES[style].say : LENGTH[level]);
  if (noMatch) {
    lines.push("The lecture does not cover this. Start your answer with \"Not in your lecture:\".");
  }
  if (correction) lines.push(correction);
  return lines.join("\n");
}

function pagesOf(chunks) {
  const pages = new Set();
  for (const c of chunks) {
    for (let p = c.pageStart; p <= c.pageEnd && p <= c.pageStart + 50; p++) pages.add(p);
  }
  return [...pages].sort((a, b) => a - b);
}

function normalQuestion(question) {
  return T.words(question).join(" ");
}

function cacheRef(uid, key) {
  return db.doc(`users/${uid}/nubiAnswerCache/${key}`);
}

exports.nubiAsk = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const question = stringValue(
      request.data.question, 1200,
    );
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );
    const style = T.STYLES[request.data.style] ? String(request.data.style) : "";
    // Sent by the buttons on the section card ("Explain
    // this section simply"): always about the lecture.
    const aboutSection = request.data.aboutSection === true;
    const sectionIndex = Number.isInteger(Number(request.data.section))
      ? Number(request.data.section) : 0;

    if (!question) {
      throw new HttpsError(
        "invalid-argument",
        "Question is required.",
      );
    }

    const sessions = db.collection(`users/${uid}/tutorSessions`);
    const requestedId = stringValue(request.data.sessionId, 100);
    const sessionRef = requestedId ? sessions.doc(requestedId) : sessions.doc();
    let session = {};
    if (requestedId) {
      const existing = await sessionRef.get();
      if (!existing.exists ||
          (existing.data().sourceId || "") !== sourceId) {
        fail("Invalid tutoring session.");
      }
      session = existing.data();
    }

    let source = null;
    let text = null;
    let section = null;
    if (sourceId) {
      source = (await requireSource(uid, sourceId)).data;
      text = await loadText(sourceId);
      section = sectionAt(source, sectionIndex);
    }

    const config = await C.aiConfig();
    const recent = Array.isArray(session.recent) ? session.recent : [];
    const followUp = Boolean(style) || (recent.length > 0 && T.isFollowUp(question));
    const level = T.levelFor(question, style);
    const plan = T.LEVELS[level];
    const parts = Boolean(text && text.data.pagesAreParts);

    const save = async (reply, cached) => {
      const turn = [
        {role: "user", text: clip(question, 400)},
        {role: "assistant", text: clip(reply.answer, 700)},
      ];
      const all = [...recent, ...turn];
      const keep = all.slice(-6);
      const dropped = all.slice(0, -6)
        .filter((m) => m.role === "user")
        .map((m) => clip(m.text, 120));
      const batch = db.batch();
      const messages = sessionRef.collection("messages");
      batch.create(messages.doc(), {
        role: "user",
        text: question,
        style,
        createdAt: now(),
      });
      batch.create(messages.doc(), {
        role: "assistant",
        text: reply.answer,
        verification: reply.verification,
        pages: reply.pages,
        pagesAreParts: parts,
        level: reply.level,
        cached,
        createdAt: now(),
      });
      batch.set(sessionRef, {
        sourceId,
        title: session.title ||
          (source ? source.title : clip(question, 60)),
        lastActivity: now(),
        lastAnswer: reply.answer.slice(0, 300),
        sectionIndex,
        recent: keep,
        earlier: [...(session.earlier || []), ...dropped].slice(-6),
        messageCount: C.admin.firestore.FieldValue.increment(2),
        ...(requestedId ? {} : {createdAt: now()}),
      }, {merge: true});
      await batch.commit();
    };

    // The same question about the same lecture again: the
    // saved answer is reused, no AI request.
    const cacheKey = followUp ? "" : hash([
      sourceId, sectionIndex, normalQuestion(question),
      PROMPT_VERSION, text ? text.data.rev : 0,
    ].join("|"));
    if (cacheKey) {
      const hit = await cacheRef(uid, cacheKey).get();
      if (hit.exists && millis(hit.data().expiresAt) > Date.now()) {
        const reply = hit.data().reply;
        await save(reply, true);
        return {...reply, sessionId: sessionRef.id, cached: true, pagesAreParts: parts};
      }
    }

    // Only the chunks that answer this question.
    let picked = [];
    let context = "";
    let scored = [];
    const pages = sectionPages(section);
    let outside = false;
    if (text) {
      // A question whose own words appear nowhere in the
      // lecture is about something else: no lecture text
      // is sent, and the answer is marked as general.
      const ownTerms = T.queryWeights(question);
      outside = !followUp && !aboutSection && ownTerms.size > 0 &&
        !T.scoreChunks(text.parsed, ownTerms).some((s) => s.score > 0);
      if (!outside) {
        const extra = [];
        const lastQuestion = [...recent].reverse().find((m) => m.role === "user");
        if (followUp && lastQuestion) extra.push(lastQuestion.text);
        if (section) extra.push(section.title);
        scored = T.scoreChunks(text.parsed, T.queryWeights(question, extra), {pages});
        picked = await chunksOf(sourceId, text, T.pickChunks(scored, level, {pages}));
        context = T.contextText(picked, parts);
      }
    }

    const history = recent.slice(-plan.history).map((m) => ({
      role: m.role === "user" ? "user" : "assistant",
      content: m.text,
    }));
    const earlier = followUp && Array.isArray(session.earlier) && session.earlier.length
      ? [{role: "system", content: `Earlier questions in this chat: ${session.earlier.join(" | ")}`}]
      : [];
    const noMatch = Boolean(text) && (outside || !picked.length);
    const ask = (prompt) => [
      {role: "system", content: text ? QA_SYSTEM : GENERAL_SYSTEM},
      ...earlier,
      ...history,
      {role: "user", content: prompt},
    ];

    let answer = await generateText(
      {uid, feature: "tutor", sourceId},
      ask(lecturePrompt({
        question, style, level, context, noMatch, section,
        title: text ? source.title : undefined,
      })),
      plan.output,
      {effort: plan.effort},
    );

    let verification = text ? "supported" : "general";
    let usedPages = pagesOf(picked);

    if (text && picked.length) {
      let support = V.answerSupport(answer, context, usedPages, config.verify);
      verification = V.answerVerdict(support, true, config.verify);

      // Most of the answer is not in the lecture: one more
      // try with more of the lecture, a note on what was
      // wrong and, if set, the stronger fallback model.
      if (verification === "unsupported") {
        const wider = await chunksOf(sourceId, text, T.pickChunks(scored, 4, {pages}));
        const widerContext = T.contextText(wider, parts);
        const strong = config.fallbackOnLowSupport !== false && config.fallbackModel
          ? String(config.fallbackModel) : undefined;
        const second = await generateText(
          {uid, feature: "tutorRetry", sourceId},
          ask(lecturePrompt({
            question, style, level: 4, context: widerContext, section,
            title: source.title,
            correction: "Your first answer had statements not found in the lecture, for example: " +
              support.weak.slice(0, 3).map((s) => `"${s}"`).join("; ") +
              ". Answer again using only the lecture, and put anything else after \"Not in your lecture:\".",
          })),
          T.LEVELS[4].output,
          {effort: "medium", skipQuota: true, model: strong},
        ).catch(() => "");
        if (second) {
          const again = V.answerSupport(second, widerContext, pagesOf(wider), config.verify);
          if (again.ratio >= support.ratio) {
            answer = second;
            support = again;
            usedPages = pagesOf(wider);
          }
          verification = V.answerVerdict(support, true, config.verify);
        }
      }
    } else if (noMatch) {
      verification = "general";
      if (!V.GENERAL_MARKER.test(answer)) {
        answer = `Not in your lecture:\n${answer}`;
      }
    }

    const reply = {answer, verification, pages: usedPages, level};
    await save(reply, false);

    if (cacheKey && (verification === "supported" || verification === "general")) {
      await cacheRef(uid, cacheKey).set({
        sourceId,
        reply,
        createdAt: now(),
        expiresAt: C.admin.firestore.Timestamp.fromMillis(
          Date.now() + ANSWER_CACHE_DAYS * 86400000,
        ),
      });
    }

    return {...reply, sessionId: sessionRef.id, cached: false, pagesAreParts: parts};
  },
);

//===================================================
// MCQs AND FLASHCARDS: only when asked, 3, 5 or 10,
// each backed by a sentence quoted from the lecture.
//===================================================

const MCQ_SCHEMA = {
  name: "mcqs",
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["questions"],
    properties: {
      questions: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["question", "options", "correctIndex", "explanation", "sourceQuote", "page", "topic"],
          properties: {
            question: {type: "string"},
            options: {type: "array", items: {type: "string"}},
            correctIndex: {type: "integer"},
            explanation: {type: "string"},
            sourceQuote: {type: "string"},
            page: {type: "integer"},
            topic: {type: "string"},
          },
        },
      },
    },
  },
};

const CARD_SCHEMA = {
  name: "flashcards",
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["cards"],
    properties: {
      cards: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["front", "back", "type", "sourceQuote", "page"],
          properties: {
            front: {type: "string"},
            back: {type: "string"},
            type: {type: "string", enum: ["basic", "cloze", "clinical"]},
            sourceQuote: {type: "string"},
            page: {type: "integer"},
          },
        },
      },
    },
  },
};

const CHECK_SCHEMA = {
  name: "answer_check",
  schema: {
    type: "object",
    additionalProperties: false,
    required: ["answers"],
    properties: {
      answers: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: ["i", "correctIndex"],
          properties: {
            i: {type: "integer"},
            correctIndex: {type: "integer"},
          },
        },
      },
    },
  },
};

function avoidLine(previous) {
  if (!previous.length) return "";
  return `- Do not repeat these earlier ones: ${previous.slice(-12).map((q) => `"${clip(q, 90)}"`).join("; ")}\n`;
}

function mcqPrompt(count, material, parts, previous) {
  return `Write exactly ${count} multiple-choice question${count === 1 ? "" : "s"} for university students from the LECTURE below.
Return JSON {"questions":[{"question":string,"options":[4 strings],"correctIndex":int,"explanation":string,"sourceQuote":string,"page":int,"topic":string}]}.
- Each question tests one important fact, definition, mechanism or classification in the lecture.
- Exactly 4 options and exactly one correct answer; wrong options are plausible but clearly wrong by the lecture.
- No "all of the above", "none of the above" or combined options.
- sourceQuote: copy word for word the lecture sentence that proves the answer (8 to 40 words).
- page: the number in brackets before that sentence.
- explanation: 1 or 2 sentences that agree with the lecture.
${avoidLine(previous)}LECTURE:
${T.contextText(material, parts)}`;
}

function cardPrompt(count, material, parts, previous) {
  return `Write exactly ${count} flashcard${count === 1 ? "" : "s"} for university students from the LECTURE below.
Return JSON {"cards":[{"front":string,"back":string,"type":"basic"|"cloze"|"clinical","sourceQuote":string,"page":int}]}.
- One idea per card. front: a clear question or prompt; for cloze cards put ____ where the missing words go.
- back: short and exact, using the lecture's own terms and definitions.
- sourceQuote: copy word for word the lecture sentence that proves the back (8 to 40 words).
- page: the number in brackets before that sentence.
${avoidLine(previous)}LECTURE:
${T.contextText(material, parts)}`;
}

function checkPrompt(items) {
  return `For each question, use ONLY its quote to choose the correct option (0 to 3).
If the quote does not decide it, or two options fit, answer -1.
Return JSON {"answers":[{"i":int,"correctIndex":int}]}.
${items.map((q, i) => `Q${i}: ${q.question}
${q.options.map((o, k) => `${k}) ${o}`).join("\n")}
Quote: "${q.sourceQuote}"`).join("\n\n")}`;
}

function setSize(value, fallback) {
  const n = Number(value);
  if (SET_SIZES.includes(n)) return n;
  // Older app versions offered 7, 12 and 15.
  if (n === 7) return 5;
  if (n > 10) return 10;
  if (value === undefined || value === null) return fallback;
  invalid("Choose 3, 5 or 10.");
  return fallback;
}

function setMaterial(count) {
  return count <= 1 ? 3000 : count <= 3 ? 5000 : count <= 5 ? 7000 : 11000;
}

// Makes up to `count` questions that pass every check.
// Missing ones are asked for once more from other parts
// of the lecture; questions the rules find weak get one
// AI check of their answer key. Never more than `count`.
async function makeMcqs(uid, sourceId, text, opts) {
  const config = await C.aiConfig();
  const parts = text.data.pagesAreParts === true;
  const index = text.parsed;
  const previous = opts.previous || [];
  const who = {uid, feature: opts.feature || "quiz", sourceId};

  const first = T.studyChunks(index, {
    count: opts.count, pages: opts.pages, seed: opts.seed, maxChars: setMaterial(opts.count),
  });
  const material = await chunksOf(sourceId, text, first.map((c) => c.i));
  const data = await generateJson(
    who,
    mcqPrompt(opts.count, material, parts, previous),
    250 + opts.count * 220,
    {schema: MCQ_SCHEMA},
  );
  let kept = V.checkMcqs(data.questions, material, previous, config.verify).kept;

  if (kept.length < opts.count) {
    const missing = opts.count - kept.length;
    const next = T.studyChunks(index, {
      count: missing, pages: opts.pages, seed: (opts.seed || 0) + 1,
      maxChars: setMaterial(missing), exclude: first.map((c) => c.i),
    });
    const more = await chunksOf(sourceId, text, next.map((c) => c.i));
    const seen = [...previous, ...kept.map((q) => q.question)];
    const extra = await generateJson(
      who,
      mcqPrompt(missing, more, parts, seen),
      250 + missing * 220,
      {schema: MCQ_SCHEMA, skipQuota: true},
    ).catch(() => null);
    if (extra) {
      kept = kept.concat(V.checkMcqs(extra.questions, more, seen, config.verify).kept);
    }
  }
  kept = kept.slice(0, opts.count);

  const mode = String(config.verifyMcqs || "weak");
  const toCheck = mode === "never" ? [] :
    kept.filter((q) => mode === "always" || q.strength === "weak");
  if (toCheck.length) {
    const result = await generateJson(
      {uid, feature: "quizCheck", sourceId},
      checkPrompt(toCheck),
      150 + toCheck.length * 40,
      {schema: CHECK_SCHEMA, skipQuota: true, effort: "medium"},
    ).catch(() => null);
    const answers = new Map(((result && result.answers) || [])
      .map((a) => [Number(a.i), Number(a.correctIndex)]));
    // A question is kept only if the check picks the same
    // answer from the quote alone.
    kept = kept.filter((q) => {
      const k = toCheck.indexOf(q);
      return k < 0 || answers.get(k) === q.correctIndex;
    });
  }
  return kept;
}

async function makeCards(uid, sourceId, text, opts) {
  const config = await C.aiConfig();
  const parts = text.data.pagesAreParts === true;
  const index = text.parsed;
  const previous = opts.previous || [];
  const who = {uid, feature: "flashcards", sourceId};

  const first = T.studyChunks(index, {
    count: opts.count, pages: opts.pages, seed: opts.seed, maxChars: setMaterial(opts.count),
  });
  const material = await chunksOf(sourceId, text, first.map((c) => c.i));
  const data = await generateJson(
    who,
    cardPrompt(opts.count, material, parts, previous),
    200 + opts.count * 130,
    {schema: CARD_SCHEMA},
  );
  let kept = V.checkFlashcards(data.cards, material, previous, config.verify).kept;

  if (kept.length < opts.count) {
    const missing = opts.count - kept.length;
    const next = T.studyChunks(index, {
      count: missing, pages: opts.pages, seed: (opts.seed || 0) + 1,
      maxChars: setMaterial(missing), exclude: first.map((c) => c.i),
    });
    const more = await chunksOf(sourceId, text, next.map((c) => c.i));
    const seen = [...previous, ...kept.map((c) => c.front)];
    const extra = await generateJson(
      who,
      cardPrompt(missing, more, parts, seen),
      200 + missing * 130,
      {schema: CARD_SCHEMA, skipQuota: true},
    ).catch(() => null);
    if (extra) {
      kept = kept.concat(V.checkFlashcards(extra.cards, more, seen, config.verify).kept);
    }
  }
  return kept.slice(0, opts.count);
}

async function earlierSets(uid, collection, sourceId, field) {
  const snap = await db.collection(`users/${uid}/${collection}`)
    .where("sourceId", "==", sourceId)
    .limit(20)
    .get();
  const texts = [];
  for (const doc of snap.docs) {
    for (const item of doc.data()[collection === "quizzes" ? "questions" : "cards"] || []) {
      if (item && item[field]) texts.push(String(item[field]));
    }
  }
  return {count: snap.size, texts};
}

exports.nubiCheckpoint = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );
    const index = Number(request.data.section);

    const {data} =
      await requireSource(uid, sourceId);

    const section = sectionOf(data, index);
    const id = hash(
      `${uid}:${sourceId}:${index}`,
    );

    const ref = db.doc(
      `nubiPrivateCheckpoints/${id}`,
    );

    let snap = await ref.get();
    let question;

    if (snap.exists) {
      question = snap.data();
    } else {
      const text = await loadText(sourceId);
      const made = await makeMcqs(uid, sourceId, text, {
        count: 1, pages: sectionPages(section), seed: index,
      });
      if (!made.length) {
        fail("NUBi could not make a checked question for this section. Please try again.");
      }
      question = made[0];

      try {
        await ref.create({
          uid,
          sourceId,
          section: index,
          question: question.question,
          options: question.options,
          correctIndex: question.correctIndex,
          explanation: question.explanation,
          topic: question.topic,
          page: question.page,
        });
      } catch (error) {
        if (error.code !== 6) throw error;
        snap = await ref.get();
        question = snap.data();
      }
    }

    return {
      question: question.question,
      options: question.options,
      section: index,
    };
  },
);

exports.nubiCheckpointAnswer = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );
    const index = Number(request.data.section);
    const choice = Number(request.data.choice);

    const {ref, data} =
      await requireSource(uid, sourceId);
    sectionOf(data, index);

    if (!Number.isInteger(choice) ||
        choice < 0 || choice > 3) {
      fail("Invalid choice.");
    }

    const questionRef = db.doc(
      `nubiPrivateCheckpoints/${hash(
        `${uid}:${sourceId}:${index}`,
      )}`,
    );
    const questionSnap = await questionRef.get();

    if (!questionSnap.exists) {
      fail("Start this checkpoint first.");
    }

    const question = questionSnap.data();
    const correct =
      choice === question.correctIndex;

    const answerRef = db.doc(
      `users/${uid}/checkpointAnswers/${hash(
        `${sourceId}:${index}`,
      )}`,
    );

    const firstAttempt = await db.runTransaction(
      async (tx) => {
        const existing = await tx.get(answerRef);
        if (existing.exists) return false;

        tx.create(answerRef, {
          sourceId,
          section: index,
          choice,
          correct,
          createdAt: now(),
        });

        if (correct) {
          tx.update(ref, {
            completedSections:
              C.admin.firestore.FieldValue
                .arrayUnion(index),
            currentSection: Math.min(
              index + 1,
              data.sections.length - 1,
            ),
            updatedAt: now(),
          });
        }
        return true;
      },
    );

    let earned = 0;

    if (firstAttempt && correct) {
      earned += await grantXp(
        uid,
        `checkpoint:${sourceId}:${index}`,
        "checkpoint",
        XP.checkpoint,
      );
      earned += await grantXp(
        uid,
        `section:${sourceId}:${index}`,
        "tutorSection",
        XP.tutorSection,
      );
    }

    return {
      correct,
      correctIndex: question.correctIndex,
      explanation: question.explanation,
      page: question.page || null,
      earned,
      firstAttempt,
    };
  },
);

exports.nubiCreateQuiz = onCall(
  {...callableOptions, timeoutSeconds: 300},
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );

    const count = setSize(request.data.count, 5);
    const {data} =
      await requireSource(uid, sourceId);
    const section = request.data.section === undefined || request.data.section === null
      ? null : sectionAt(data, Number(request.data.section));

    const text = await loadText(sourceId);
    const earlier = await earlierSets(uid, "quizzes", sourceId, "question");
    const questions = await makeMcqs(uid, sourceId, text, {
      count,
      pages: sectionPages(section),
      previous: earlier.texts,
      seed: earlier.count,
    });

    if (!questions.length) {
      fail("NUBi could not make questions that match your lecture well enough. Please try again or choose another section.");
    }

    const quizRef = db.collection(
      `users/${uid}/quizzes`,
    ).doc();

    const privateRef = db.doc(
      `nubiPrivateQuizzes/${quizRef.id}`,
    );

    const publicQuestions = questions.map((q) => ({
      question: q.question,
      options: q.options,
      topic: q.topic,
      page: q.page,
    }));

    const batch = db.batch();

    batch.create(quizRef, {
      sourceId,
      title: section ? `${data.title}: ${section.title}` : data.title,
      count: questions.length,
      requested: count,
      questions: publicQuestions,
      pagesAreParts: text.data.pagesAreParts === true,
      mode: "practice",
      createdAt: now(),
    });

    batch.create(privateRef, {
      uid,
      sourceId,
      questions: questions.map((q) => ({
        question: q.question,
        options: q.options,
        correctIndex: q.correctIndex,
        explanation: q.explanation,
        topic: q.topic,
        page: q.page,
        sourceQuote: q.sourceQuote,
      })),
    });

    await batch.commit();

    return {quizId: quizRef.id, count: questions.length, requested: count};
  },
);

exports.nubiQuizAnswer = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const quizId = stringValue(
      request.data.quizId, 100,
    );
    const index = Number(request.data.question);
    const choice = Number(request.data.choice);

    const quizRef = db.doc(
      `users/${uid}/quizzes/${quizId}`,
    );
    const secretRef = db.doc(
      `nubiPrivateQuizzes/${quizId}`,
    );

    const [quiz, secretQuiz] = await Promise.all([
      quizRef.get(),
      secretRef.get(),
    ]);

    if (!quiz.exists ||
        !secretQuiz.exists ||
        secretQuiz.data().uid !== uid) {
      fail("Quiz not found.");
    }

    const question =
      secretQuiz.data().questions[index];

    if (!question ||
        !Number.isInteger(choice) ||
        choice < 0 || choice > 3) {
      fail("Invalid question or choice.");
    }

    const attemptRef = quizRef
      .collection("answers")
      .doc(String(index));

    const created = await db.runTransaction(
      async (tx) => {
        const old = await tx.get(attemptRef);
        if (old.exists) return false;

        tx.create(attemptRef, {
          choice,
          correct:
            choice === question.correctIndex,
          createdAt: now(),
        });
        return true;
      },
    );

    let earned = 0;
    const correct =
      choice === question.correctIndex;

    if (created && correct) {
      earned = await grantXp(
        uid,
        `quiz:${quizId}:${index}`,
        "mcq",
        XP.mcq,
      );
    }

    return {
      correct,
      correctIndex: question.correctIndex,
      explanation: question.explanation,
      page: question.page || null,
      earned,
      firstAttempt: created,
    };
  },
);

exports.nubiCreateFlashcards = onCall(
  {...callableOptions, timeoutSeconds: 300},
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );
    const count = setSize(request.data.count, 10);
    const {data} =
      await requireSource(uid, sourceId);
    const section = request.data.section === undefined || request.data.section === null
      ? null : sectionAt(data, Number(request.data.section));

    const text = await loadText(sourceId);
    const earlier = await earlierSets(uid, "flashcardDecks", sourceId, "front");
    const made = await makeCards(uid, sourceId, text, {
      count,
      pages: sectionPages(section),
      previous: earlier.texts,
      seed: earlier.count,
    });

    if (!made.length) {
      fail("NUBi could not make flashcards that match your lecture well enough. Please try again.");
    }

    const cards = made.map((card) => ({
      front: card.front,
      back: card.back,
      type: card.type,
      page: card.page,
      intervalDays: 0,
      nextDueAt: 0,
      reviewed: 0,
    }));

    const deck = db.collection(
      `users/${uid}/flashcardDecks`,
    ).doc();

    await deck.create({
      sourceId,
      title: section ? `${data.title}: ${section.title}` : data.title,
      cards,
      requested: count,
      pagesAreParts: text.data.pagesAreParts === true,
      createdAt: now(),
      updatedAt: now(),
    });

    return {deckId: deck.id, count: cards.length, requested: count};
  },
);

exports.nubiReviewCard = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const deckId = stringValue(
      request.data.deckId, 100,
    );
    const index = Number(request.data.cardIndex);
    const rating = stringValue(
      request.data.rating, 10,
    );

    if (!["again", "hard", "good", "easy"]
        .includes(rating)) {
      fail("Invalid review rating.");
    }

    const ref = db.doc(
      `users/${uid}/flashcardDecks/${deckId}`,
    );

    const result = await db.runTransaction(
      async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) fail("Deck not found.");

        const cards = snap.data().cards || [];
        const card = cards[index];

        if (!card) fail("Card not found.");

        const current = Date.now();

        if ((card.nextDueAt || 0) > current) {
          fail("This card is not due for review.");
        }

        const previous = card.intervalDays || 0;
        const intervals = {
          again: 0,
          hard: Math.max(1, previous),
          good: Math.max(2, previous * 2 || 2),
          easy: Math.max(4, previous * 3 || 4),
        };

        const nextDays = intervals[rating];

        cards[index] = {
          ...card,
          reviewed: (card.reviewed || 0) + 1,
          intervalDays: nextDays,
          nextDueAt: current +
            (rating === "again"
              ? 10 * 60 * 1000
              : nextDays * 86400000),
          lastRating: rating,
        };

        tx.update(ref, {
          cards,
          updatedAt: now(),
        });

        return {
          reviewNumber: cards[index].reviewed,
          nextDueAt: cards[index].nextDueAt,
        };
      },
    );

    let earned = 0;

    if (rating === "good" || rating === "easy") {
      earned = await grantXp(
        uid,
        `card:${deckId}:${index}:${
          result.reviewNumber
        }`,
        "flashcard",
        XP.flashcard,
      );
    }

    return {...result, earned};
  },
);

//===================================================
// PHOTOS: "Describe picture" (only when the student asks)
//===================================================

// Groq's picture model reads the photo itself, labels
// included; no other service is used.
function visionPrompt() {
  return `A medical or science student uploaded this picture to study it. Describe it for studying:
1. What kind of picture it is (diagram, histology slide, X-ray, chart, slide...).
2. Every label and every piece of text exactly as written, and what each one points to.
3. The main structures or findings and why they matter.
Say clearly when you are not sure what something is. Do not guess a diagnosis.`;
}

exports.nubiDescribeImage = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(request.data.sourceId, 100);
    const {ref, data} = await requireSource(uid, sourceId);
    if (data.kind !== "image") fail("Only photos can be described.");
    if (data.visualDescription) {
      return {description: data.visualDescription, cached: true};
    }

    const text = await loadText(sourceId);
    // Someone with the very same photo already asked.
    let description = String(text.data.visualDescription || "");
    const cached = Boolean(description);

    if (!description) {
      const config = await C.aiConfig();
      const model = C.visionModel(config);
      if (!model || (config.features && config.features.vision === false)) {
        fail("Picture reading is turned off for now.");
      }
      const file = bucket().file(data.storagePath);
      const [meta] = await file.getMetadata();
      if (Number(meta.size || 0) > MAX_VISION_BYTES) {
        fail("This photo is too big for picture reading (up to 3 MB). Please add a smaller copy.");
      }
      const [buffer] = await file.download();
      const mime = String(meta.contentType || "image/jpeg");
      description = await generateText(
        {uid, feature: "vision", sourceId},
        [{
          role: "user",
          content: [
            {type: "text", text: visionPrompt()},
            {type: "image_url", image_url: {url: `data:${mime};base64,${buffer.toString("base64")}`}},
          ],
        }],
        900,
        {model, noFallback: true},
      );

      // Saved with the photo's text, so the tutor can use it
      // and the picture is never sent to the AI again.
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(textRef(sourceId));
        const doc = snap.data() || {};
        if (doc.visualDescription) return;
        const chunk = {
          i: Number(doc.chunkCount) || 0,
          text: `AI picture description (made by AI from the photo, check it):\n${description}`,
          pageStart: 1,
          pageEnd: 1,
          heading: "AI picture description",
        };
        tx.set(chunkRef(sourceId, chunk.i), chunk);
        tx.set(textRef(sourceId), {
          visualDescription: description,
          index: [...(doc.index || []), T.indexEntry(chunk)],
          chunkCount: chunk.i + 1,
          rev: Date.now(),
        }, {merge: true});
      });
    }

    await ref.set({visualDescription: description, updatedAt: now()}, {merge: true});
    return {description, cached};
  },
);

//===================================================
// DELETING
//===================================================

exports.nubiDeleteSet = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const id = stringValue(request.data.id, 100);
    const kind = request.data.kind;
    if (!id || !["quiz", "deck"].includes(kind)) invalid("Invalid set.");

    if (kind === "quiz") {
      const quiz = db.doc(`users/${uid}/quizzes/${id}`);
      if (!(await quiz.get()).exists) fail("Quiz not found.");
      await db.recursiveDelete(quiz);
      const hidden = db.doc(`nubiPrivateQuizzes/${id}`);
      const snap = await hidden.get();
      if (snap.exists && snap.data().uid === uid) await hidden.delete();
    } else {
      const deck = db.doc(`users/${uid}/flashcardDecks/${id}`);
      if (!(await deck.get()).exists) fail("Deck not found.");
      await deck.delete();
    }
    return {deleted: true};
  },
);

exports.nubiDeleteSource = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const sourceId = stringValue(
      request.data.sourceId, 100,
    );

    const ref = sourceRef(uid, sourceId);
    const existing = await ref.get();

    if (!existing.exists) {
      fail("Source not found.");
    }

    const dependentCollections = [
      "quizzes",
      "flashcardDecks",
      "tutorSessions",
      "nubiAnswerCache",
    ];

    for (const collection of dependentCollections) {
      const query = await db.collection(
        `users/${uid}/${collection}`,
      ).where(
        "sourceId", "==", sourceId,
      ).get();

      for (const doc of query.docs) {
        if (collection === "quizzes") {
          await db.doc(`nubiPrivateQuizzes/${doc.id}`).delete();
        }
        await db.recursiveDelete(doc.ref);
      }
    }

    const checkpoints = await db.collection("nubiPrivateCheckpoints")
      .where("uid", "==", uid)
      .where("sourceId", "==", sourceId)
      .get();
    for (const doc of checkpoints.docs) await doc.ref.delete();

    // The student asked to delete the lecture, so the
    // original file goes too.
    for (const folder of ["documents", "images"]) {
      await bucket().deleteFiles({
        prefix: `students/${uid}/${folder}/${sourceId}/`,
      }).catch((error) => console.warn("NUBi file not deleted", error.message));
    }

    // The stored text is shared by everyone who uploaded the
    // same file; it is removed when the last one deletes it.
    const lastOwner = await db.runTransaction(async (tx) => {
      const snap = await tx.get(textRef(sourceId));
      if (!snap.exists) return false;
      const owners = {...(snap.data().owners || {})};
      delete owners[uid];
      if (!Object.keys(owners).length) {
        tx.delete(textRef(sourceId));
        return true;
      }
      tx.update(textRef(sourceId), {
        [`owners.${uid}`]: C.admin.firestore.FieldValue.delete(),
      });
      return false;
    });
    if (lastOwner) await db.recursiveDelete(textRef(sourceId));

    await db.recursiveDelete(ref);

    return {
      deleted: true,
      message:
        "Associated generated records deleted. "
        + "Previously earned XP is retained.",
    };
  },
);

exports.nubiSetRankingOptIn = onCall(
  callableOptions,
  async (request) => {
    const uid = userId(request);
    const enabled = request.data.enabled === true;

    await db.doc(
      `users/${uid}/nubiSettings/current`,
    ).set({
      leaderboardOptIn: enabled,
      updatedAt: now(),
    }, {merge: true});

    // Existing ranking records must be hidden or
    // removed when the student opts out.
    if (!enabled) {
      for (const period of C.periods()) {
        await db.doc(
          `nubiRankings/${period}/players/${uid}`,
        ).delete();
      }
    }

    return {enabled};
  },
);
