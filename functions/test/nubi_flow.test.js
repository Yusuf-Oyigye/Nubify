"use strict";

// The whole NUBi flow against a fake Firebase and a fake
// Groq: upload → read → ask → MCQs → flashcards → photos →
// budget → delete. Run from the functions folder:
//   npm test

const test = require("node:test");
const assert = require("node:assert");
const crypto = require("node:crypto");
const Module = require("node:module");
const {fakeAdmin} = require("./fake_firebase");
const {LECTURE, makePdf} = require("./nubi_fixtures");

const {admin, db, bucket} = fakeAdmin();
const realLoad = Module._load;
Module._load = function(request, ...rest) {
  if (request === "firebase-admin") return admin;
  return realLoad.call(this, request, ...rest);
};
process.env.GROQ_API_KEY = "test-key";

const N = require("../nubi_learning");

// Settings and spending are cached for a minute; tests
// move the clock forward to see changes at once.
const realNow = Date.now;
let shift = 0;
Date.now = () => realNow() + shift;
const nextMinute = () => {
  shift += 61000;
};

//---------------------------------------------------
// Fake Groq and fake Google Vision
//---------------------------------------------------

const POOL = [
  {question: "Which cells secrete glucagon?", options: ["Alpha cells", "Beta cells", "Delta cells", "Follicular cells"], correctIndex: 0,
    explanation: "Glucagon is secreted by alpha cells when blood glucose falls.", sourceQuote: "Glucagon is secreted by alpha cells when blood glucose falls.", page: 3, topic: "Glucagon"},
  {question: "Through which transporters does insulin increase glucose uptake into muscle and fat?", options: ["GLUT2", "SGLT1", "GLUT4", "Sodium iodide symporter"], correctIndex: 2,
    explanation: "Insulin increases glucose uptake into muscle and fat through GLUT4 transporters.", sourceQuote: "Insulin lowers blood glucose by increasing glucose uptake into muscle and fat through GLUT4 transporters.", page: 2, topic: "Insulin"},
  {question: "What causes type 1 diabetes?", options: ["Insulin resistance", "Autoimmune destruction of beta cells", "Excess glucagon", "Thyroid peroxidase deficiency"], correctIndex: 1,
    explanation: "Type 1 diabetes is caused by autoimmune destruction of beta cells, so insulin is absent.", sourceQuote: "Type 1 diabetes is caused by autoimmune destruction of beta cells, so insulin is absent.", page: 4, topic: "Diabetes"},
  {question: "Which enzyme oxidises iodide to iodine in the thyroid?", options: ["Deiodinase", "Carbonic anhydrase", "Lipase", "Thyroid peroxidase"], correctIndex: 3,
    explanation: "Iodide is oxidised to iodine by thyroid peroxidase at the apical membrane.", sourceQuote: "Iodide is oxidised to iodine by thyroid peroxidase at the apical membrane.", page: 5, topic: "Thyroid"},
  {question: "Which zone of the adrenal cortex makes aldosterone?", options: ["Zona glomerulosa", "Zona fasciculata", "Zona reticularis", "Adrenal medulla"], correctIndex: 0,
    explanation: "The zona glomerulosa makes aldosterone.", sourceQuote: "The zona glomerulosa makes aldosterone.", page: 6, topic: "Adrenal"},
];
const INVENTED = {question: "Which organ makes insulin at night?", options: ["Liver", "Kidney", "Spleen", "Lung"], correctIndex: 0,
  explanation: "The liver makes insulin at night.", sourceQuote: "Insulin is made by the liver at night during deep sleep.", page: 2, topic: "Insulin"};

const CARDS = [
  {front: "Which zone of the adrenal cortex makes cortisol?", back: "Zona fasciculata", type: "basic", sourceQuote: "The zona fasciculata makes cortisol.", page: 6},
  {front: "Which cells secrete insulin?", back: "Beta cells of the pancreas", type: "basic", sourceQuote: "Insulin is secreted by beta cells of the pancreas when blood glucose rises.", page: 2},
  {front: "Type 1 diabetes: ____ destruction of beta cells", back: "Autoimmune", type: "cloze", sourceQuote: "Type 1 diabetes is caused by autoimmune destruction of beta cells, so insulin is absent.", page: 4},
  {front: "What does glucagon stimulate in the liver?", back: "Glycogenolysis and gluconeogenesis", type: "basic", sourceQuote: "Glucagon raises blood glucose by stimulating glycogenolysis and gluconeogenesis in the liver.", page: 3},
  {front: "What does insulin do to bone?", back: "Stimulates osteoclasts", type: "basic", sourceQuote: "Insulin stimulates osteoclasts in bone at night.", page: 2},
];

const calls = [];
const script = {tutor: [], mcqExtra: [], checkWrong: false};

function inMaterial(prompt, quote) {
  return prompt.replace(/\s+/g, " ").includes(quote.replace(/\s+/g, " ").slice(0, 30));
}

function reply(content, usage = {prompt_tokens: 500, completion_tokens: 300, total_tokens: 800,
  completion_tokens_details: {reasoning_tokens: 100}}) {
  return {ok: true, status: 200, headers: {get: () => "req_test"},
    json: async () => ({id: "chat_test", choices: [{message: {content}, finish_reason: "stop"}], usage})};
}

global.fetch = async (url, init) => {
  const body = JSON.parse(init.body);
  // NUBi talks to Groq only: any other address is a bug.
  if (!url.startsWith("https://api.groq.com/")) {
    calls.push({url, body, kind: "other"});
    throw new Error(`unexpected call to ${url}`);
  }

  const schema = body.response_format && body.response_format.json_schema && body.response_format.json_schema.name;
  const last = body.messages[body.messages.length - 1];
  const prompt = typeof last.content === "string" ? last.content : last.content[0].text;
  calls.push({url, body, kind: schema || (Array.isArray(last.content) ? "vision" : "text"), prompt});

  if (schema === "outline") {
    return reply(JSON.stringify({subject: "Endocrine physiology", sections: [
      {title: "Pancreatic hormones", brief: "Insulin is secreted by beta cells of the pancreas when blood glucose rises. Glucagon is secreted by alpha cells when blood glucose falls.", pageStart: 1, pageEnd: 4},
      {title: "Thyroid hormone synthesis", brief: "Iodide is oxidised to iodine by thyroid peroxidase. Coupling of MIT and DIT forms T3.", pageStart: 5, pageEnd: 5},
      {title: "Adrenal cortex", brief: "The moon is made of cheese and orbits the stadium every Tuesday afternoon.", pageStart: 6, pageEnd: 6},
    ]}));
  }
  if (schema === "mcqs") {
    const want = Number(/Write exactly (\d+)/.exec(prompt)[1]);
    const extra = script.mcqExtra.shift() || [];
    const fit = POOL.filter((q) => inMaterial(prompt, q.sourceQuote) && !prompt.includes(`"${q.question}`));
    return reply(JSON.stringify({questions: [...extra, ...fit].slice(0, want)}));
  }
  if (schema === "flashcards") {
    const want = Number(/Write exactly (\d+)/.exec(prompt)[1]);
    return reply(JSON.stringify({cards: CARDS.filter((c) => c.page === 2 || inMaterial(prompt, c.sourceQuote)).slice(0, want)}));
  }
  if (schema === "answer_check") {
    const n = (prompt.match(/^Q\d+:/gm) || []).length;
    const answers = [];
    for (let i = 0; i < n; i++) {
      const block = prompt.split(/^Q\d+:/m)[i + 1];
      const right = /alpha cells when blood sugar/.test(block) ? 0 : 1;
      answers.push({i, correctIndex: script.checkWrong ? 3 : right});
    }
    return reply(JSON.stringify({answers}));
  }
  if (Array.isArray(last.content)) {
    return reply("A histology picture of thyroid follicles. Labels: Thyroid follicle, Colloid, Follicular cell, Parafollicular C cell.");
  }
  const next = script.tutor.shift();
  if (next) return reply(next);
  return reply("Glucagon is secreted by alpha cells when blood glucose falls [p.3]. It raises blood glucose by stimulating glycogenolysis and gluconeogenesis in the liver [p.3].");
};

//---------------------------------------------------
// Helpers
//---------------------------------------------------

const sha = (bytes) => crypto.createHash("sha256").update(bytes).digest("hex");
const as = (uid, data) => ({auth: {uid}, data});
const groqCalls = () => calls.filter((c) => c.url.includes("groq.com")).length;

const pdf = makePdf(LECTURE.map((p) => p.text.split("\n")));
const pdfId = sha(pdf);

function upload(uid, bytes, kind = "documents", ext = "pdf", contentType = "application/pdf") {
  const id = sha(bytes);
  bucket.files.set(`students/${uid}/${kind}/${id}/original.${ext}`, {bytes, contentType});
  return id;
}

//---------------------------------------------------
// Tests (in order: later ones use earlier results)
//---------------------------------------------------

test("a PDF is read once: pages, chunks, outline, original kept", async () => {
  upload("u1", pdf);
  const out = await N.nubiProcessSource.run(as("u1", {sourceId: pdfId, filename: "Endocrine lecture.pdf", kind: "document"}));
  assert.equal(out.existing, false);
  assert.equal(out.pages, 6);

  const source = (await db.doc(`users/u1/learningSources/${pdfId}`).get()).data();
  assert.equal(source.status, "ready");
  assert.equal(source.processingStatus, "ready");
  assert.equal(source.storagePath, `students/u1/documents/${pdfId}/original.pdf`);
  assert.equal(source.documentHash, pdfId);
  assert.equal(source.numberOfPages, 6);
  assert.ok(source.chunkCount >= 4);
  assert.equal(source.extractedTextReference, `nubiDocText/${pdfId}`);
  assert.equal(source.totalSections, 3);
  // The unbacked AI brief was replaced with the lecture's own words.
  assert.doesNotMatch(source.sections[2].brief, /cheese/);
  assert.match(source.sections[2].brief, /zona/i);

  const chunks = db.under(`nubiDocText/${pdfId}/chunks/`);
  assert.equal(chunks.length, source.chunkCount);
  assert.ok(chunks.every((c) => c.data.pageStart >= 1 && c.data.pageEnd <= 6));
  assert.ok(bucket.files.has(source.storagePath), "original PDF still in Storage");
  assert.equal(groqCalls(), 1, "one AI call: the outline");
});

test("the same file again is not read again", async () => {
  const before = calls.length;
  const out = await N.nubiProcessSource.run(as("u1", {sourceId: pdfId, filename: "Endocrine lecture.pdf", kind: "document"}));
  assert.equal(out.existing, true);
  assert.equal(calls.length, before);
});

test("another student with the same file reuses the text, privately", async () => {
  upload("u2", pdf);
  const before = groqCalls();
  const out = await N.nubiProcessSource.run(as("u2", {sourceId: pdfId, filename: "my copy.pdf", kind: "document"}));
  assert.equal(out.reused, true);
  assert.equal(groqCalls(), before, "no second outline");
  const text = (await db.doc(`nubiDocText/${pdfId}`).get()).data();
  assert.deepEqual(Object.keys(text.owners).sort(), ["u1", "u2"]);
  // u2 has their own record and their own original file.
  assert.ok((await db.doc(`users/u2/learningSources/${pdfId}`).get()).exists);
  assert.ok(bucket.files.has(`students/u2/documents/${pdfId}/original.pdf`));
});

test("a student cannot claim a file they did not upload", async () => {
  // u3 puts different bytes under u1's fingerprint.
  bucket.files.set(`students/u3/documents/${pdfId}/original.pdf`, {bytes: Buffer.from("%PDF-1.4 fake"), contentType: "application/pdf"});
  await assert.rejects(
    N.nubiProcessSource.run(as("u3", {sourceId: pdfId, filename: "x.pdf", kind: "document"})),
    /does not match/,
  );
  const source = (await db.doc(`users/u3/learningSources/${pdfId}`).get()).data();
  assert.equal(source.status, "failed");
  assert.match(source.processingError, /does not match/);
  await assert.rejects(N.nubiAsk.run(as("u3", {question: "What is insulin?", sourceId: pdfId})), /not ready/);
  const text = (await db.doc(`nubiDocText/${pdfId}`).get()).data();
  assert.equal(text.owners.u3, undefined);
});

test("signed-out requests are refused", async () => {
  await assert.rejects(N.nubiAsk.run({data: {question: "Hi"}}), /sign in/);
  await assert.rejects(N.nubiProcessSource.run({data: {sourceId: pdfId}}), /sign in/);
});

let sessionId;

test("a simple question gets a small context and a short answer", async () => {
  const before = calls.length;
  const out = await N.nubiAsk.run(as("u1", {question: "What is glucagon?", sourceId: pdfId, section: 0}));
  const call = calls[calls.length - 1];
  assert.equal(calls.length - before, 1, "one AI call");
  assert.equal(out.level, 1);
  assert.equal(out.verification, "supported");
  assert.ok(out.pages.includes(3));
  assert.equal(call.body.model, "openai/gpt-oss-20b");
  assert.equal(call.body.reasoning_effort, "low");
  assert.equal(call.body.max_completion_tokens, 450 + 1024);
  assert.match(call.prompt, /glucagon/i);
  assert.doesNotMatch(call.prompt, /thyroglobulin/i, "unrelated pages left out");
  assert.ok(call.prompt.length < 2600, `prompt ${call.prompt.length} chars`);
  sessionId = out.sessionId;

  const session = (await db.doc(`users/u1/tutorSessions/${sessionId}`).get()).data();
  assert.equal(session.recent.length, 2);
  const messages = db.under(`users/u1/tutorSessions/${sessionId}/messages/`);
  assert.equal(messages.length, 2);
  assert.equal(messages[1].data.verification, "supported");
});

test("the same question again is answered from the cache", async () => {
  const before = groqCalls();
  const out = await N.nubiAsk.run(as("u1", {question: "what is GLUCAGON", sourceId: pdfId, section: 0}));
  assert.equal(out.cached, true);
  assert.equal(groqCalls(), before);
  // The cache is per student: u2 asking the same gets a fresh answer.
  const other = await N.nubiAsk.run(as("u2", {question: "What is glucagon?", sourceId: pdfId, section: 0}));
  assert.equal(other.cached, false);
});

test("a complex question gets more of the lecture and more room", async () => {
  script.tutor.push("Step 1: Iodide is actively taken up into the follicular cell by the sodium iodide symporter on the basolateral membrane [p.5]. Step 2: Iodide is oxidised to iodine by thyroid peroxidase at the apical membrane [p.5]. Step 3: Iodine is attached to tyrosine residues on thyroglobulin, forming MIT and DIT [p.5].");
  const out = await N.nubiAsk.run(as("u1", {question: "Explain the entire mechanism of thyroid hormone synthesis", sourceId: pdfId, section: 1}));
  const call = calls[calls.length - 1];
  assert.equal(out.level, 3);
  assert.equal(call.body.reasoning_effort, "medium");
  assert.equal(call.body.max_completion_tokens, 1600 + 4096);
  assert.match(call.prompt, /iodide/i);
  assert.match(call.prompt, /thyroglobulin/i);
  assert.equal(out.verification, "supported");
});

test("a question outside the lecture is labelled as general knowledge", async () => {
  script.tutor.push("Lionel Messi won the football world cup with Argentina in Qatar.");
  const out = await N.nubiAsk.run(as("u1", {question: "Who won the football world cup in Qatar?", sourceId: pdfId, section: 0}));
  assert.equal(out.verification, "general");
  assert.match(out.answer, /^Not in your lecture:/);
  assert.match(calls[calls.length - 1].prompt, /does not cover this/);
});

test("an invented answer is caught and tried once more with the fallback model", async () => {
  await db.doc("platformConfig/nubiAi").set({model: "openai/gpt-oss-20b", fallbackModel: "openai/gpt-oss-120b",
    prices: [{model: "openai/gpt-oss-120b", input: 0.15, output: 0.6}]});
  nextMinute();
  script.tutor.push("Insulin is produced by the adrenal medulla during deep sleep cycles. Its main effect is stimulating bone resorption by osteoclasts in elderly patients.");
  script.tutor.push("Insulin is secreted by beta cells of the pancreas when blood glucose rises [p.2]. Insulin lowers blood glucose by increasing glucose uptake into muscle and fat through GLUT4 transporters [p.2].");
  const before = groqCalls();
  const out = await N.nubiAsk.run(as("u1", {question: "Explain how insulin works", sourceId: pdfId, section: 0}));
  assert.equal(groqCalls() - before, 2, "second try only because the first failed");
  const retry = calls[calls.length - 1];
  assert.equal(retry.body.model, "openai/gpt-oss-120b");
  assert.match(retry.prompt, /not found in the lecture/);
  assert.equal(out.verification, "supported");
  assert.match(out.answer, /beta cells/);
  const usage = db.under("nubiUsage/").map((u) => u.data);
  const retryUsage = usage.find((u) => u.feature === "tutorRetry");
  assert.equal(retryUsage.model, "openai/gpt-oss-120b");
  assert.ok(retryUsage.estimatedCostUsd > 0);
  await db.doc("platformConfig/nubiAi").set({});
  nextMinute();
});

test("a follow-up chip sends the recent chat and is not cached", async () => {
  script.tutor.push("Glucagon is secreted by alpha cells when blood glucose falls [p.3], and it raises blood glucose.");
  const out = await N.nubiAsk.run(as("u1", {question: "Simpler", style: "simpler", sourceId: pdfId, section: 0, sessionId}));
  const call = calls[calls.length - 1];
  assert.equal(out.level, 1);
  assert.equal(out.cached, false);
  assert.ok(call.body.messages.some((m) => m.role === "assistant"), "history included");
  assert.match(call.prompt, /more simply/);
});

let quizId;

test("3 MCQs: checked against the lecture, answer keys hidden", async () => {
  script.mcqExtra.push([INVENTED]);
  const out = await N.nubiCreateQuiz.run(as("u1", {sourceId: pdfId, count: 3}));
  assert.equal(out.requested, 3);
  assert.equal(out.count, 3);
  quizId = out.quizId;
  const quiz = (await db.doc(`users/u1/quizzes/${quizId}`).get()).data();
  assert.equal(quiz.questions.length, 3);
  assert.ok(quiz.questions.every((q) => q.correctIndex === undefined), "no answer key in the student's copy");
  assert.ok(quiz.questions.every((q) => q.page >= 1));
  assert.ok(!quiz.questions.some((q) => /at night/.test(q.question)), "invented question dropped");
  const hidden = (await db.doc(`nubiPrivateQuizzes/${quizId}`).get()).data();
  assert.equal(hidden.uid, "u1");
  assert.ok(hidden.questions.every((q) => Number.isInteger(q.correctIndex)));

  const answer = await N.nubiQuizAnswer.run(as("u1", {quizId, question: 0, choice: hidden.questions[0].correctIndex}));
  assert.equal(answer.correct, true);
  assert.ok(answer.page >= 1);
});

test("10 MCQs: only the questions that pass are given, never filler", async () => {
  const out = await N.nubiCreateQuiz.run(as("u1", {sourceId: pdfId, count: 10}));
  assert.equal(out.requested, 10);
  assert.ok(out.count < 10, `got ${out.count}`);
  assert.ok(out.count >= 1);
  const quiz = (await db.doc(`users/u1/quizzes/${out.quizId}`).get()).data();
  const all = quiz.questions.map((q) => q.question);
  assert.equal(new Set(all).size, all.length, "no duplicates");
});

test("weak questions get the AI answer-key check; a mismatch is dropped", async () => {
  const weak = {...POOL[0], question: "Which pancreatic cells release glucagon when glucose drops?",
    sourceQuote: "Glucagon is secreted by alpha cells when blood sugar falls."};
  script.mcqExtra.push([weak]);
  script.checkWrong = true;
  const before = calls.filter((c) => c.kind === "answer_check").length;
  const out = await N.nubiCreateQuiz.run(as("u2", {sourceId: pdfId, count: 3}));
  assert.equal(calls.filter((c) => c.kind === "answer_check").length - before, 1);
  const quiz = (await db.doc(`users/u2/quizzes/${out.quizId}`).get()).data();
  assert.ok(!quiz.questions.some((q) => q.question === weak.question));
  script.checkWrong = false;
});

test("only 3, 5 or 10 can be asked for", async () => {
  await assert.rejects(N.nubiCreateQuiz.run(as("u1", {sourceId: pdfId, count: 4})), /3, 5 or 10/);
});

let deckId;

test("flashcards: checked, saved in My Deck, reopened without AI", async () => {
  const out = await N.nubiCreateFlashcards.run(as("u1", {sourceId: pdfId, count: 5}));
  assert.equal(out.requested, 5);
  deckId = out.deckId;
  const deck = (await db.doc(`users/u1/flashcardDecks/${deckId}`).get()).data();
  assert.ok(deck.cards.length >= 1 && deck.cards.length <= 5);
  assert.ok(!deck.cards.some((c) => /osteoclasts/.test(c.back)), "unbacked card dropped");
  assert.ok(deck.cards.every((c) => c.page >= 1));
  const before = groqCalls();
  await db.doc(`users/u1/flashcardDecks/${deckId}`).get();
  await N.nubiReviewCard.run(as("u1", {deckId, cardIndex: 0, rating: "good"}));
  assert.equal(groqCalls(), before, "studying a saved deck uses no AI");
});

test("deleting a set removes it and its hidden answers", async () => {
  await N.nubiDeleteSet.run(as("u1", {kind: "quiz", id: quizId}));
  assert.equal((await db.doc(`users/u1/quizzes/${quizId}`).get()).exists, false);
  assert.equal((await db.doc(`nubiPrivateQuizzes/${quizId}`).get()).exists, false);
  await N.nubiDeleteSet.run(as("u1", {kind: "deck", id: deckId}));
  assert.equal((await db.doc(`users/u1/flashcardDecks/${deckId}`).get()).exists, false);
  await assert.rejects(N.nubiDeleteSet.run(as("u2", {kind: "deck", id: deckId})), /not found/);
});

test("a fully scanned PDF is refused clearly; picture pages in a typed PDF are skipped", async () => {
  const scan = makePdf([[], []]);
  const scanId = upload("u1", scan);
  await assert.rejects(
    N.nubiProcessSource.run(as("u1", {sourceId: scanId, filename: "scan.pdf", kind: "document"})),
    /scanned \(pictures of pages\)/,
  );
  const mixed = makePdf([["Adrenal medulla", "The adrenal medulla is part of the adrenal gland and is studied with the cortex in this lecture."], []]);
  const id = upload("u1", mixed);
  await N.nubiProcessSource.run(as("u1", {sourceId: id, filename: "mixed.pdf", kind: "document"}));
  const source = (await db.doc(`users/u1/learningSources/${id}`).get()).data();
  assert.equal(source.status, "ready");
  assert.equal(source.extractionStatus, "text");
  assert.equal(calls.filter((c) => c.kind === "other").length, 0, "no Google Vision or other service");
});

test("a photo is only saved; NUBi looks at it once when asked", async () => {
  const photo = Buffer.from("fake-jpeg-bytes-of-a-thyroid-histology-slide");
  const id = upload("u1", photo, "images", "jpg", "image/jpeg");
  const groqBefore = groqCalls();
  await N.nubiProcessSource.run(as("u1", {sourceId: id, filename: "thyroid.jpg", kind: "image"}));
  assert.equal(groqCalls(), groqBefore, "no AI just for adding a photo");
  const source = (await db.doc(`users/u1/learningSources/${id}`).get()).data();
  assert.equal(source.kind, "image");
  assert.equal(source.extractionStatus, "none");
  assert.equal(source.fewText, true);
  assert.equal(db.under(`nubiDocText/${id}/chunks/`).length, 0);
  assert.equal(calls.filter((c) => c.kind === "other").length, 0);

  const first = await N.nubiDescribeImage.run(as("u1", {sourceId: id}));
  const call = calls[calls.length - 1];
  assert.equal(call.kind, "vision");
  assert.equal(call.body.model, "qwen/qwen3.6-27b");
  assert.equal(call.body.reasoning_effort, undefined);
  assert.match(call.body.messages[0].content[1].image_url.url, /^data:image\/jpeg;base64,/);
  assert.match(first.description, /Colloid/);
  const again = await N.nubiDescribeImage.run(as("u1", {sourceId: id}));
  assert.equal(again.cached, true);
  assert.equal(calls[calls.length - 1], call, "the photo is not sent twice");
  const text = (await db.doc(`nubiDocText/${id}`).get()).data();
  assert.equal(text.chunkCount, 1, "description saved for the tutor");
  // The tutor now answers from the saved description.
  script.tutor.push("The colloid fills the thyroid follicle [p.1].");
  await N.nubiAsk.run(as("u1", {question: "What is the colloid in this thyroid follicle?", sourceId: id}));
  assert.match(calls[calls.length - 1].prompt, /AI picture description/);
});

test("usage and spending are recorded from real token counts", async () => {
  const usage = db.under("nubiUsage/").map((u) => u.data).filter((u) => u.provider === "groq");
  assert.ok(usage.length >= 10);
  assert.ok(usage.every((u) => u.inputTokens === 500 && u.outputTokens === 300 && u.reasoningTokens === 100));
  const month = usage[0].month;
  const spend = (await db.doc(`nubiSpend/${month}`).get()).data();
  assert.ok(spend.requests >= usage.length);
  assert.ok(spend.costUsd > 0);
  assert.ok(spend.features.tutor.requests >= 4);
  const mine = (await db.doc(`nubiSpend/${month}/students/u1`).get()).data();
  assert.ok(mine.costUsd > 0);
});

test("budget: the Super Admin is told, and the chosen policy applies", async () => {
  const month = db.under("nubiUsage/")[0].data.month;
  await db.doc("platformConfig/nubiAi").set({monthlyBudgetUsd: 0.001, budgetPolicy: "essential"});
  nextMinute();
  await assert.rejects(
    N.nubiCreateQuiz.run(as("u1", {sourceId: pdfId, count: 3})),
    /used this month's AI budget/,
  );
  // Asking questions still works.
  const out = await N.nubiAsk.run(as("u1", {question: "Describe the adrenal cortex zones", sourceId: pdfId, section: 2}));
  assert.ok(out.answer);
  const alerts = db.under("notifications/").map((n) => n.data).filter((n) => n.type === "aiBudget");
  assert.equal(alerts.length, 1);
  assert.equal(alerts[0].receiverId, "kLMNyzE7q9eoatfHuZrXZ7sb7vb2");
  assert.ok((await db.doc(`nubiSpend/${month}`).get()).data().alerted[100]);
  await db.doc("platformConfig/nubiAi").set({});
  nextMinute();
});

test("daily upload limits: new files count, retries and known files do not", async () => {
  await db.doc("platformConfig/nubiAi").set({dailyFileUploads: 2, dailyPhotoUploads: 1});
  nextMinute();
  const files = [1, 2, 3].map((n) => makePdf([[`Lecture ${n}`,
    `Cortisol is made in the zona fasciculata of the adrenal cortex, note ${n}.`,
    "Aldosterone is made in the zona glomerulosa and controls sodium balance."]]));
  // u4 adds two new files: fine.
  for (const bytes of files.slice(0, 2)) {
    const id = upload("u4", bytes);
    await N.nubiProcessSource.run(as("u4", {sourceId: id, filename: "l.pdf", kind: "document"}));
  }
  // Opening a file already added does not count.
  const again = await N.nubiProcessSource.run(as("u4", {sourceId: sha(files[0]), filename: "l.pdf", kind: "document"}));
  assert.equal(again.existing, true);
  // The third new file today is refused, and its upload is not kept.
  const third = upload("u4", files[2]);
  const path = `students/u4/documents/${third}/original.pdf`;
  await assert.rejects(
    N.nubiProcessSource.run(as("u4", {sourceId: third, filename: "l.pdf", kind: "document"})),
    (e) => /You can add 2 lecture files a day/.test(e.message) &&
      e.details.reason === "dailyFiles" && e.details.limit === 2,
  );
  assert.equal(bucket.files.has(path), false);
  assert.equal((await db.doc(`users/u4/learningSources/${third}`).get()).exists, false);
  // Photos have their own limit.
  const p1 = upload("u4", Buffer.from("photo-one"), "images", "jpg", "image/jpeg");
  await N.nubiProcessSource.run(as("u4", {sourceId: p1, filename: "a.jpg", kind: "image"}));
  const p2 = upload("u4", Buffer.from("photo-two"), "images", "jpg", "image/jpeg");
  await assert.rejects(
    N.nubiProcessSource.run(as("u4", {sourceId: p2, filename: "b.jpg", kind: "image"})),
    /You can add 1 photo a day/,
  );
  // "Try again" on a file that failed does not count twice.
  bucket.files.set(`students/u5/documents/${pdfId}/original.pdf`, {bytes: Buffer.from("%PDF-1.4 broken"), contentType: "application/pdf"});
  await db.doc("platformConfig/nubiAi").set({dailyFileUploads: 1});
  nextMinute();
  await assert.rejects(N.nubiProcessSource.run(as("u5", {sourceId: pdfId, filename: "x.pdf", kind: "document"})), /does not match/);
  await assert.rejects(N.nubiProcessSource.run(as("u5", {sourceId: pdfId, filename: "x.pdf", kind: "document"})), /does not match/);
  await db.doc("platformConfig/nubiAi").set({});
  nextMinute();
});

test("deleting a lecture removes the file; shared text stays until the last owner", async () => {
  await N.nubiDeleteSource.run(as("u1", {sourceId: pdfId}));
  assert.equal(bucket.files.has(`students/u1/documents/${pdfId}/original.pdf`), false);
  assert.equal((await db.doc(`users/u1/learningSources/${pdfId}`).get()).exists, false);
  assert.equal(db.under(`users/u1/tutorSessions/`).filter((d) => d.data.sourceId === pdfId).length, 0);
  assert.ok((await db.doc(`nubiDocText/${pdfId}`).get()).exists, "u2 still uses it");
  await N.nubiDeleteSource.run(as("u2", {sourceId: pdfId}));
  assert.equal((await db.doc(`nubiDocText/${pdfId}`).get()).exists, false);
  assert.equal(db.under(`nubiDocText/${pdfId}/`).length, 0);
});
