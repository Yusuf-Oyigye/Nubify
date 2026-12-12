"use strict";

// Talking to Groq: retries, errors, fallback, limits and
// token records, against a fake Groq. Run from the
// functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const Module = require("node:module");
const {fakeAdmin} = require("./fake_firebase");

const {admin, db} = fakeAdmin();
const realLoad = Module._load;
Module._load = function(request, ...rest) {
  if (request === "firebase-admin") return admin;
  return realLoad.call(this, request, ...rest);
};
process.env.GROQ_API_KEY = "test-key";
const core = require("../nubi_core");

const realNow = Date.now;
let shift = 0;
Date.now = () => realNow() + shift;

let replies = [];
const sent = [];
global.fetch = async (url, init) => {
  sent.push({url, body: JSON.parse(init.body), auth: init.headers.Authorization});
  const r = replies.shift();
  if (r instanceof Error) throw r;
  return {
    ok: r.status === 200,
    status: r.status,
    headers: {get: (h) => (r.headers || {})[h.toLowerCase()] || null},
    json: async () => r.body,
  };
};

const ok = (content, usage, finish = "stop") => ({
  status: 200,
  headers: {"x-request-id": "req_1"},
  body: {id: "chat_1", choices: [{message: {content}, finish_reason: finish}], usage},
});
const small = {prompt_tokens: 1, completion_tokens: 1, total_tokens: 2};

async function fresh(config) {
  for (const key of [...db.docs.keys()]) db.docs.delete(key);
  sent.length = 0;
  replies = [];
  if (config) await db.doc("platformConfig/nubiAi").set(config);
  shift += 61000;
}

const usage = () => db.under("nubiUsage/").map((d) => d.data);
const quota = (uid) => db.under(`nubiQuotas/${uid}_`)[0].data;

test("a normal answer: right model, key, thinking level, cost and quota", async () => {
  await fresh();
  replies = [ok("Insulin lowers blood glucose.", {
    prompt_tokens: 500, completion_tokens: 300, total_tokens: 800,
    completion_tokens_details: {reasoning_tokens: 120},
  })];
  const text = await core.generateText({uid: "u1", feature: "tutor", sourceId: "s1"}, "What is insulin?", 1100);
  assert.equal(text, "Insulin lowers blood glucose.");
  assert.equal(sent[0].url, "https://api.groq.com/openai/v1/chat/completions");
  assert.equal(sent[0].auth, "Bearer test-key");
  assert.equal(sent[0].body.model, "openai/gpt-oss-20b");
  assert.equal(sent[0].body.reasoning_effort, "low");
  assert.equal(sent[0].body.max_completion_tokens, 1100 + 1024);
  const u = usage()[0];
  assert.deepEqual([u.inputTokens, u.outputTokens, u.reasoningTokens, u.totalTokens], [500, 300, 120, 800]);
  // 500 × $0.075/M + 300 × $0.30/M
  assert.equal(u.estimatedCostUsd, 0.0001275);
  assert.equal(u.status, "ok");
  assert.equal(u.sourceId, "s1");
  assert.equal(quota("u1").count, 1);
});

test("busy (429): waits and tries again", async () => {
  await fresh();
  replies = [{status: 429, headers: {"retry-after": "1"}, body: {error: {code: "rate_limit_exceeded"}}}, ok("Done", small)];
  assert.equal(await core.generateText({uid: "u1", feature: "tutor"}, "Q"), "Done");
  assert.equal(sent.length, 2);
});

test("bad key (401): no retry, request given back, clear message", async () => {
  await fresh();
  replies = [{status: 401, body: {error: {code: "invalid_api_key"}}}];
  await assert.rejects(core.generateText({uid: "u1", feature: "tutor"}, "Q"), /not set up/);
  assert.equal(sent.length, 1);
  assert.equal(quota("u1").count, 0);
  assert.equal(usage()[0].status, "error");
  assert.equal(usage()[0].errorCode, "401");
});

test("strict JSON shape for GPT-OSS, fences removed", async () => {
  await fresh();
  replies = [ok("```json\n{\"questions\":[1,2]}\n```", small)];
  const schema = {name: "x", schema: {type: "object"}};
  assert.deepEqual(await core.generateJson({uid: "u1", feature: "import"}, "JSON", 2500, {schema}), {questions: [1, 2]});
  assert.equal(sent[0].body.response_format.type, "json_schema");
  assert.equal(sent[0].body.response_format.json_schema.strict, true);
  assert.equal(sent[0].body.reasoning_effort, "medium");
});

test("strict shape refused by the provider: asks again for plain JSON", async () => {
  await fresh();
  replies = [{status: 400, body: {error: {code: "invalid_request_error"}}}, ok("{\"a\":1}", small)];
  const out = await core.generateJson({uid: "u1", feature: "import"}, "JSON", 500, {schema: {name: "x", schema: {}}});
  assert.deepEqual(out, {a: 1});
  assert.deepEqual(sent[1].body.response_format, {type: "json_object"});
});

test("an old Gemini setting is ignored and the admin output cap applies", async () => {
  await fresh({model: "gemini-3.5-flash-lite", maxOutputTokens: 600});
  replies = [ok("x", small)];
  await core.generateText({uid: "u1", feature: "tutor"}, "Q", 1100);
  assert.equal(sent[0].body.model, "openai/gpt-oss-20b");
  assert.equal(sent[0].body.max_completion_tokens, 600 + 1024);
});

test("main model down three times: the fallback model answers", async () => {
  await fresh({model: "openai/gpt-oss-20b", fallbackModel: "openai/gpt-oss-120b"});
  replies = [{status: 503, body: {}}, {status: 503, body: {}}, {status: 503, body: {}}, ok("from fallback", small)];
  assert.equal(await core.generateText({uid: "u1", feature: "tutor"}, "Q"), "from fallback");
  assert.equal(sent[3].body.model, "openai/gpt-oss-120b");
  assert.equal(usage()[0].fallbackUsed, true);
  // No price was typed for the fallback model: cost unknown, not guessed.
  assert.equal(usage()[0].estimatedCostUsd, null);
});

test("cut short with no text: clear message, tokens still recorded", async () => {
  await fresh();
  replies = [ok("", {prompt_tokens: 5, completion_tokens: 2124, total_tokens: 2129}, "length")];
  await assert.rejects(core.generateText({uid: "u1", feature: "tutor"}, "Q"), /ran out of room/);
  assert.equal(usage()[0].status, "empty");
  assert.equal(usage()[0].outputTokens, 2124);
});

test("Groq's own JSON check failed (json_validate_failed): tried again", async () => {
  await fresh();
  replies = [{status: 400, body: {error: {code: "json_validate_failed"}}}, ok("{\"cards\":[]}", small)];
  assert.deepEqual(await core.generateJson({uid: "u1", feature: "import"}, "JSON"), {cards: []});
});

test("network down: three tries, then a friendly message", async () => {
  await fresh();
  replies = [new TypeError("fetch failed"), new TypeError("fetch failed"), new TypeError("fetch failed")];
  await assert.rejects(core.generateText({uid: "u1", feature: "tutor"}, "Q"), /could not answer/);
  assert.equal(sent.length, 3);
});

test("seventh request in a minute is refused before any AI call", async () => {
  await fresh();
  for (let i = 0; i < 6; i++) {
    replies.push(ok("a", small));
    await core.generateText({uid: "u2", feature: "tutor"}, "Q");
  }
  await assert.rejects(core.generateText({uid: "u2", feature: "tutor"}, "Q"), /Slow down/);
  assert.equal(sent.length, 6);
});

test("daily limit per student", async () => {
  await fresh({perStudentDailyLimit: 1});
  replies = [ok("a", small)];
  await core.generateText({uid: "u3", feature: "tutor"}, "Q");
  await assert.rejects(core.generateText({uid: "u3", feature: "tutor"}, "Q"), /daily limit/);
});

test("a feature the admin turned off is refused, nothing sent", async () => {
  await fresh({features: {mindrush: false}});
  await assert.rejects(core.generateJson({uid: "u1", feature: "mindrush"}, "JSON"), /turned off/);
  assert.equal(sent.length, 0);
});

test("budget policy 'limit' lowers the daily limit once the budget is used", async () => {
  await fresh({monthlyBudgetUsd: 1, budgetPolicy: "limit", budgetDailyLimit: 1});
  const month = core.cairoDay().slice(0, 7);
  await db.doc(`nubiSpend/${month}`).set({costUsd: 2});
  replies = [ok("a", small)];
  await core.generateText({uid: "u4", feature: "tutor"}, "Q");
  await assert.rejects(core.generateText({uid: "u4", feature: "tutor"}, "Q"), /daily limit/);
});

test("follow-up calls inside one student action do not use another request", async () => {
  await fresh({perStudentDailyLimit: 1});
  replies = [ok("a", small), ok("b", small)];
  await core.generateText({uid: "u5", feature: "tutor"}, "Q");
  await core.generateText({uid: "u5", feature: "tutorRetry"}, "Q", 500, {skipQuota: true});
  assert.equal(quota("u5").count, 1);
  assert.equal(usage().length, 2, "both still recorded");
});
