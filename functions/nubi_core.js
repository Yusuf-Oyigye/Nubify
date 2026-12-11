
"use strict";

const crypto = require("node:crypto");
const admin = require("firebase-admin");
const {HttpsError} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();
const now = () => admin.firestore.FieldValue.serverTimestamp();

//===================================================
// AI PROVIDER: GROQ (GPT-OSS 20B)
//
// The key is a server secret, set once from a terminal:
//   firebase functions:secrets:set GROQ_API_KEY
// It never goes to the app, Firestore, or the logs.
//===================================================

const groqKey = defineSecret("GROQ_API_KEY");

// Kept under the old name so nothing else has to change.
const secret = groqKey;

// Any OpenAI-style chat API can be added here later
// (its address and its own secret). The admin settings
// pick one by name ("provider"); Groq is the default.
const PROVIDERS = Object.freeze({
  groq: {
    url: "https://api.groq.com/openai/v1/chat/completions",
    key: groqKey,
  },
});

const DEFAULT_PROVIDER = "groq";
const DEFAULT_MODEL = "openai/gpt-oss-20b";

// Reads pictures when a student asks for it. GPT-OSS
// reads text only. The admin page can change it, or
// switch picture reading off.
const DEFAULT_VISION_MODEL = "qwen/qwen3.6-27b";

// US dollars per 1 million tokens, used only to estimate
// cost on the admin dashboard. Check the price on
// console.groq.com before relying on it. Other models
// get a price only from platformConfig/nubiAi.prices;
// without one their cost is saved as unknown (null).
const DEFAULT_PRICES = Object.freeze({
  "openai/gpt-oss-20b": {input: 0.075, output: 0.30},
});

// Google Cloud Vision text reading (OCR), per page or
// picture, after the first 1,000 free each month.
const DEFAULT_OCR_PAGE_PRICE = 0.0015;

// GPT-OSS thinks before it answers, and its thinking is
// billed as output. Low effort keeps everyday answers
// cheap; making quiz questions gets more thought, because
// a wrong answer key teaches students something false.
const EFFORT = Object.freeze({
  tutor: "low",
  import: "medium",
  quiz: "medium",
  quizCheck: "medium",
  flashcards: "low",
  mindrush: "medium",
  other: "low",
});

// Room for that thinking on top of the answer itself.
// You pay only for tokens actually produced, so this is
// a safety ceiling, not a cost.
const THINKING_ROOM = Object.freeze({
  low: 1024,
  medium: 4096,
  high: 8192,
});

const ATTEMPT_TIMEOUT_MS = 45000;
const TOTAL_DEADLINE_MS = 120000;
const MAX_ATTEMPTS = 3;

// Busy, overloaded or briefly broken: worth another try.
const RETRY_STATUSES = new Set([408, 429, 498, 500, 502, 503, 504]);

const REGION = "europe-west1";

const MAX_DAILY_AI = 30;
const MAX_GLOBAL_DAILY_AI = 2000;
const MAX_PER_MINUTE = 6;
const MAX_DAILY_XP = 1500;

// Gets the monthly budget alerts (same account as the
// Super Admin in admin.js).
const BUDGET_ALERT_UID = "kLMNyzE7q9eoatfHuZrXZ7sb7vb2";
const BUDGET_ALERTS = [50, 80, 100];

// Features still allowed when the "essential" budget
// policy is on and the month's budget is used up.
const ESSENTIAL = new Set(["tutor", "import"]);

const XP = Object.freeze({
  tutorSection: 20,
  checkpoint: 30,
  mcq: 20,
  flashcard: 5,
  group: 20,
  mindrush: 100,
  steal: 50,
  streak3: 50,
  streak5: 100,
});

const callableOptions = {
  region: REGION,
  enforceAppCheck: true,
  secrets: [groqKey],
  memory: "1GiB",
  timeoutSeconds: 180,
  maxInstances: 4,
};

function userId(request) {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError(
      "unauthenticated",
      "Please sign in to Nubify.",
    );
  }
  return uid;
}

function stringValue(value, max = 500) {
  return typeof value === "string"
    ? value.trim().slice(0, max)
    : "";
}

function hash(value) {
  return crypto
    .createHash("sha256")
    .update(value)
    .digest("hex");
}

function userRef(uid) {
  return db.doc(`users/${uid}`);
}

function sourceRef(uid, id) {
  return db.doc(
    `users/${uid}/learningSources/${id}`,
  );
}

function dayKey() {
  return new Date().toISOString().slice(0, 10);
}

function weekKey() {
  const d = new Date();
  d.setUTCHours(0, 0, 0, 0);
  const day = (d.getUTCDay() + 6) % 7;
  d.setUTCDate(d.getUTCDate() - day);
  return d.toISOString().slice(0, 10);
}

function periods() {
  const day = dayKey();
  const month = day.slice(0, 7);
  return [
    `day_${day}`,
    `week_${weekKey()}`,
    `month_${month}`,
    "all",
  ];
}

//===================================================
// SETTINGS FROM THE ADMIN DASHBOARD (platformConfig/nubiAi):
// provider, models, limits, budget, prices and which
// features are on. No keys: the API key stays a server
// secret.
//===================================================

let aiConfigCache = {at: 0, value: {}};

async function aiConfig() {
  if (Date.now() - aiConfigCache.at < 60000) return aiConfigCache.value;
  let value = {};
  try {
    const snap = await db.doc("platformConfig/nubiAi").get();
    value = snap.exists ? snap.data() : {};
  } catch (_) {
    value = {};
  }
  aiConfigCache = {at: Date.now(), value};
  return value;
}

function caller(value) {
  if (typeof value === "string") {
    return {uid: value, feature: "other", sourceId: ""};
  }
  return {
    uid: String((value && value.uid) || ""),
    feature: String((value && value.feature) || "other"),
    sourceId: String((value && value.sourceId) || ""),
  };
}

function requireFeature(config, feature) {
  if (config.features && config.features[feature] === false) {
    throw new HttpsError(
      "failed-precondition",
      "This NUBi feature is turned off for now.",
    );
  }
}

function cairoDay() {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Cairo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());
}

function providerName(config) {
  const name = String(config.provider || "");
  return PROVIDERS[name] ? name : DEFAULT_PROVIDER;
}

// Older settings may still name a Gemini model, which
// Groq cannot run: those are ignored.
function usableModel(name) {
  const model = String(name || "").trim();
  return model && !/^gemini/i.test(model) ? model : "";
}

function visionModel(config) {
  if (config.visionModel === undefined || config.visionModel === null) {
    return DEFAULT_VISION_MODEL;
  }
  return usableModel(config.visionModel);
}

function isGptOss(model) {
  return /^openai\/gpt-oss/.test(String(model || ""));
}

function priceOf(config, model) {
  const custom = Array.isArray(config.prices)
    ? config.prices.find((p) => p && p.model === model)
    : null;
  const price = custom || DEFAULT_PRICES[model];
  if (!price) return null;
  const input = Number(price.input);
  const output = Number(price.output);
  return Number.isFinite(input) && Number.isFinite(output)
    ? {input, output}
    : null;
}

function costOf(config, model, inputTokens, outputTokens) {
  const price = priceOf(config, model);
  if (!price) return null;
  const usd = (inputTokens * price.input +
    outputTokens * price.output) / 1000000;
  return Number(usd.toFixed(8));
}

//===================================================
// MONTHLY SPENDING AND BUDGET (nubiSpend/{month})
//===================================================

let spendCache = {at: 0, month: "", value: {}};

async function monthSpend(month) {
  if (spendCache.month === month && Date.now() - spendCache.at < 60000) {
    return spendCache.value;
  }
  let value = {};
  try {
    const snap = await db.doc(`nubiSpend/${month}`).get();
    value = snap.exists ? snap.data() : {};
  } catch (_) {
    value = {};
  }
  spendCache = {at: Date.now(), month, value};
  return value;
}

function budgetShare(config, spend) {
  const budget = Number(config.monthlyBudgetUsd) || 0;
  if (budget <= 0) return 0;
  return (Number(spend.costUsd) || 0) / budget;
}

// What happens when this month's budget is used up. The
// admin picks the policy; the student always gets a clear
// message, nothing is switched off silently.
async function applyBudget(config, feature) {
  const budget = Number(config.monthlyBudgetUsd) || 0;
  if (budget <= 0) return config;
  const spend = await monthSpend(cairoDay().slice(0, 7));
  if (budgetShare(config, spend) < 1) return config;

  const policy = String(config.budgetPolicy || "warn");
  if (policy === "limit") {
    const reduced = Number.isFinite(Number(config.budgetDailyLimit))
      ? Number(config.budgetDailyLimit) : 5;
    const current = Number.isFinite(Number(config.perStudentDailyLimit))
      ? Number(config.perStudentDailyLimit) : MAX_DAILY_AI;
    return {...config, perStudentDailyLimit: Math.min(current, reduced)};
  }
  if (policy === "essential" && !ESSENTIAL.has(feature)) {
    throw new HttpsError(
      "resource-exhausted",
      "NUBi has used this month's AI budget, so new question sets and " +
      "picture reading are paused until next month. You can still ask " +
      "NUBi questions and open everything saved in My Deck.",
    );
  }
  return config;
}

function fieldKey(value) {
  return String(value || "unknown").replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 80);
}

// Running totals for the admin page: one document per
// month (by feature, model and day) and one per student.
async function addSpend(config, entry, cost, tokens, faculty) {
  const inc = admin.firestore.FieldValue.increment;
  const day = cairoDay();
  const month = day.slice(0, 7);
  const usd = cost || 0;
  const monthRef = db.doc(`nubiSpend/${month}`);

  await Promise.all([
    monthRef.set({
      month,
      requests: inc(1),
      costUsd: inc(usd),
      inputTokens: inc(tokens.input),
      outputTokens: inc(tokens.output),
      reasoningTokens: inc(tokens.reasoning),
      errors: inc(entry.status === "error" ? 1 : 0),
      fallbackRequests: inc(entry.fallbackUsed ? 1 : 0),
      unpricedRequests: inc(cost === null ? 1 : 0),
      features: {[fieldKey(entry.feature)]: {
        requests: inc(1), costUsd: inc(usd), tokens: inc(tokens.total),
      }},
      models: {[fieldKey(entry.model)]: {
        requests: inc(1), costUsd: inc(usd), tokens: inc(tokens.total),
      }},
      days: {[day]: {requests: inc(1), costUsd: inc(usd)}},
      updatedAt: now(),
    }, {merge: true}),
    db.doc(`nubiSpend/${month}/students/${entry.uid}`).set({
      uid: entry.uid,
      faculty,
      requests: inc(1),
      costUsd: inc(usd),
      tokens: inc(tokens.total),
      updatedAt: now(),
    }, {merge: true}),
  ]);

  // Keep the cached total close to the truth between reads.
  if (spendCache.month === month) {
    spendCache.value = {
      ...spendCache.value,
      costUsd: (Number(spendCache.value.costUsd) || 0) + usd,
    };
  }
  await budgetAlerts(config, month);
}

// Tells the Super Admin once when 50%, 80% and 100% of the
// month's budget is used.
async function budgetAlerts(config, month) {
  const budget = Number(config.monthlyBudgetUsd) || 0;
  if (budget <= 0) return;
  const spend = await monthSpend(month);
  const share = budgetShare(config, spend) * 100;
  const alerted = spend.alerted || {};
  const due = BUDGET_ALERTS.filter((p) => share >= p && !alerted[p]);
  if (!due.length) return;

  const ref = db.doc(`nubiSpend/${month}`);
  const sent = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() || {};
    const done = data.alerted || {};
    const fresh = due.filter((p) => !done[p]);
    if (!fresh.length) return [];
    const update = {};
    for (const p of fresh) update[p] = true;
    tx.set(ref, {alerted: update}, {merge: true});
    const top = Math.max(...fresh);
    const spent = Number(data.costUsd) || 0;
    const notice = db.collection("notifications").doc();
    tx.set(notice, {
      notificationId: notice.id,
      receiverId: BUDGET_ALERT_UID,
      senderId: "system",
      type: "aiBudget",
      message: `NUBi AI has used ${top}% of this month's budget ` +
        `($${spent.toFixed(2)} of $${budget.toFixed(2)}).`,
      isRead: false,
      createdAt: admin.firestore.Timestamp.now(),
    });
    return fresh;
  });
  if (sent.length) {
    spendCache.value = {
      ...spendCache.value,
      alerted: {...alerted, ...Object.fromEntries(sent.map((p) => [p, true]))},
    };
  }
}

// One record per AI request, for the admin dashboard:
// who, which feature, which model, real token counts
// reported by the provider, estimated cost and result.
async function recordUsage(config, entry) {
  try {
    const usage = entry.usage || {};
    const inputTokens = Number(usage.prompt_tokens || 0);
    const outputTokens = Number(usage.completion_tokens || 0);
    const reasoningTokens = Number(
      (usage.completion_tokens_details || {}).reasoning_tokens || 0,
    );
    const cachedInputTokens = Number(
      (usage.prompt_tokens_details || {}).cached_tokens || 0,
    );
    const totalTokens = Number(usage.total_tokens || inputTokens + outputTokens);
    const cost = entry.costUsd !== undefined
      ? entry.costUsd
      : costOf(config, entry.model, inputTokens, outputTokens);
    const user = await userRef(entry.uid).get();
    const faculty = String(user.data()?.faculty || "");
    const day = cairoDay();
    await db.collection("nubiUsage").add({
      uid: entry.uid,
      faculty,
      feature: entry.feature,
      sourceId: entry.sourceId || "",
      provider: entry.provider,
      model: entry.model,
      requestId: entry.requestId || "",
      inputTokens,
      cachedInputTokens,
      outputTokens,
      reasoningTokens,
      totalTokens,
      units: Number(entry.units || 0),
      estimatedCostUsd: cost,
      fallbackUsed: entry.fallbackUsed === true,
      status: entry.status,
      errorCode: entry.errorCode || "",
      day,
      month: day.slice(0, 7),
      createdAt: now(),
    });
    await addSpend(config, entry, cost, {
      input: inputTokens,
      output: outputTokens,
      reasoning: reasoningTokens,
      total: totalTokens,
    }, faculty);
  } catch (error) {
    console.warn("NUBi usage not recorded", error.message);
  }
}

//===================================================
// TALKING TO THE AI PROVIDER
//===================================================

class AiError extends Error {
  constructor(status, code) {
    super(`AI request failed (${status || code})`);
    this.status = status;
    this.code = code;
    this.retryable = status === 0 ||
      RETRY_STATUSES.has(status) ||
      code === "json_validate_failed";
  }
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// How long to wait before the next try: what the provider
// asks for (up to 8 s), otherwise 1 s, 2 s, 4 s plus a
// little randomness so many students do not retry at once.
function backoff(attempt, retryAfter) {
  const asked = Number(retryAfter);
  if (Number.isFinite(asked) && asked > 0) {
    return Math.min(asked, 8) * 1000;
  }
  return 1000 * 2 ** attempt + Math.floor(Math.random() * 300);
}

// Reads only the error code from a failed reply. The
// message is never logged: it can repeat student text.
async function errorCode(response) {
  try {
    const body = await response.json();
    return String((body && body.error && body.error.code) ||
      (body && body.error && body.error.type) || "");
  } catch (_) {
    return "";
  }
}

async function postChat(providerKey, body, deadline) {
  const provider = PROVIDERS[providerKey];
  let lastError = new AiError(0, "deadline");

  for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
    const left = deadline - Date.now();
    if (left < 5000) break;

    let response;
    try {
      response = await fetch(provider.url, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${provider.key.value()}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(Math.min(ATTEMPT_TIMEOUT_MS, left)),
      });
    } catch (error) {
      // Timed out or the network failed: safe to try again,
      // because a chat request changes nothing on its own.
      lastError = new AiError(
        0,
        error && error.name === "TimeoutError" ? "timeout" : "network",
      );
      if (attempt < MAX_ATTEMPTS - 1) await wait(backoff(attempt));
      continue;
    }

    if (response.ok) {
      return {
        data: await response.json(),
        requestId: response.headers.get("x-request-id") || "",
      };
    }

    lastError = new AiError(response.status, await errorCode(response));
    if (!lastError.retryable) break;
    if (attempt < MAX_ATTEMPTS - 1) {
      const pause = backoff(attempt, response.headers.get("retry-after"));
      if (Date.now() + pause > deadline - 5000) break;
      await wait(pause);
    }
  }

  throw lastError;
}

function requestBody(model, messages, options) {
  const body = {
    model,
    messages,
    temperature: options.temperature,
    max_completion_tokens: options.maxTokens,
  };
  if (options.schema && isGptOss(model)) {
    // Strict mode: the reply must match this shape.
    body.response_format = {
      type: "json_schema",
      json_schema: {
        name: options.schema.name,
        strict: true,
        schema: options.schema.schema,
      },
    };
  } else if (options.json || options.schema) {
    body.response_format = {type: "json_object"};
  }
  // Only GPT-OSS models take a thinking level.
  if (isGptOss(model)) {
    body.reasoning_effort = options.effort;
  }
  return body;
}

async function postWithSchemaFallback(provider, model, messages, options, deadline) {
  try {
    return await postChat(provider, requestBody(model, messages, options), deadline);
  } catch (error) {
    // If the provider refuses the strict shape itself,
    // ask once more for plain JSON; the server checks the
    // shape afterwards anyway.
    if (options.schema && error instanceof AiError && error.status === 400 &&
        error.code !== "json_validate_failed") {
      return postChat(provider, requestBody(model, messages, {
        ...options, schema: null, json: true,
      }), deadline);
    }
    throw error;
  }
}

// Sends one request to the main model (or the model the
// caller asks for). Only when that model is down or
// overloaded (never for a bad request) is the fallback
// model from the admin settings tried.
async function callModel(config, messages, options) {
  const provider = providerName(config);
  const primary = usableModel(options.model) ||
    usableModel(config.model) || DEFAULT_MODEL;
  const fallback = options.noFallback ? "" : usableModel(config.fallbackModel);
  const deadline = Date.now() + TOTAL_DEADLINE_MS;

  try {
    const out = await postWithSchemaFallback(provider, primary, messages, options, deadline);
    return {...out, provider, model: primary, fallbackUsed: false};
  } catch (error) {
    if (!fallback || fallback === primary ||
        !(error instanceof AiError) || !error.retryable) {
      error.provider = provider;
      error.model = primary;
      throw error;
    }
    const out = await postWithSchemaFallback(provider, fallback, messages, options, deadline);
    return {...out, provider, model: fallback, fallbackUsed: true};
  }
}

// Turns provider failures into short messages for the
// student. Details go to the server log without any
// student text or key.
function studentError(error) {
  if (error instanceof HttpsError) return error;
  const status = error && error.status;
  if (status === 401 || status === 403) {
    return new HttpsError(
      "failed-precondition",
      "NUBi AI is not set up yet. Please tell the Nubify team.",
    );
  }
  if (status === 429 || status === 498) {
    return new HttpsError(
      "resource-exhausted",
      "NUBi is busy right now. Please try again in a minute.",
    );
  }
  if (error && error.code === "timeout") {
    return new HttpsError(
      "deadline-exceeded",
      "NUBi took too long to answer. Please try again.",
    );
  }
  return new HttpsError(
    "unavailable",
    "NUBi could not answer right now. Please try again.",
  );
}

function outputCap(config, limit) {
  const cap = Number(config.maxOutputTokens);
  return Number.isFinite(cap) && cap > 0 ? Math.min(limit, cap) : limit;
}

function effortFor(config, feature, asked) {
  const allowed = ["low", "medium", "high"];
  if (allowed.includes(asked)) return asked;
  const custom = config.reasoningEffort && config.reasoningEffort[feature];
  if (allowed.includes(custom)) return custom;
  return EFFORT[feature] || "low";
}

async function reserveAiUsage(uid, config = {}) {
  const perStudent = Number.isFinite(Number(config.perStudentDailyLimit)) ?
    Number(config.perStudentDailyLimit) : MAX_DAILY_AI;
  const globalLimit = Number.isFinite(Number(config.globalDailyLimit)) ?
    Number(config.globalDailyLimit) : MAX_GLOBAL_DAILY_AI;
  const perMinute = Number.isFinite(Number(config.perStudentPerMinute)) ?
    Number(config.perStudentPerMinute) : MAX_PER_MINUTE;
  const minute = Math.floor(Date.now() / 60000);
  const userQuota = db.doc(
    `nubiQuotas/${uid}_${dayKey()}`,
  );
  const globalQuota = db.doc(
    `nubiGlobalQuotas/${dayKey()}`,
  );

  await db.runTransaction(async (tx) => {
    const [a, b] = await Promise.all([
      tx.get(userQuota),
      tx.get(globalQuota),
    ]);

    const mine = a.data() || {};
    const userUsed = mine.count || 0;
    const globalUsed = b.data()?.count || 0;
    const thisMinute = mine.minute === minute ? mine.minuteCount || 0 : 0;

    if (userUsed >= perStudent ||
        globalUsed >= globalLimit) {
      throw new HttpsError(
        "resource-exhausted",
        "NUBi AI daily limit reached.",
      );
    }

    if (thisMinute >= perMinute) {
      throw new HttpsError(
        "resource-exhausted",
        "Slow down a little: try again in a minute.",
      );
    }

    tx.set(
      userQuota,
      {
        count: userUsed + 1,
        minute,
        minuteCount: thisMinute + 1,
        updatedAt: now(),
      },
      {merge: true},
    );
    tx.set(
      globalQuota,
      {count: globalUsed + 1, updatedAt: now()},
      {merge: true},
    );
  });
}

// A request that failed before any answer came back
// gives the student their daily request back.
async function releaseAiUsage(uid) {
  const minus = admin.firestore.FieldValue.increment(-1);
  try {
    await Promise.all([
      db.doc(`nubiQuotas/${uid}_${dayKey()}`)
        .set({count: minus}, {merge: true}),
      db.doc(`nubiGlobalQuotas/${dayKey()}`)
        .set({count: minus}, {merge: true}),
    ]);
  } catch (error) {
    console.warn("NUBi quota not released", error.message);
  }
}

function messagesFor(prompt, system) {
  if (Array.isArray(prompt)) return prompt;
  const messages = [];
  if (system) messages.push({role: "system", content: system});
  messages.push({role: "user", content: String(prompt)});
  return messages;
}

// Some models write their thinking inside <think> tags.
function withoutThinking(text) {
  return String(text || "").replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
}

// The shared path for every NUBi AI request: checks the
// feature is on and the budget allows it, takes one
// request from the daily quota (follow-up calls inside
// the same student action do not take another), asks the
// model, records real token usage, and returns the text.
//
// options: system, effort, json, schema, model,
// noFallback, skipQuota, meta (filled with model and
// fallback details for the caller).
async function runModel(who, prompt, limit, options) {
  const {uid, feature, sourceId} = caller(who);
  let config = await aiConfig();
  requireFeature(config, feature);
  if (!options.skipQuota) {
    config = await applyBudget(config, feature);
    await reserveAiUsage(uid, config);
  }

  const effort = effortFor(config, feature, options.effort);
  const temperature = Number.isFinite(Number(config.temperature))
    ? Number(config.temperature) : 0.2;

  let out;
  try {
    out = await callModel(config, messagesFor(prompt, options.system), {
      json: options.json === true,
      schema: options.schema || null,
      model: options.model,
      noFallback: options.noFallback === true,
      effort,
      temperature,
      maxTokens: outputCap(config, limit) + THINKING_ROOM[effort],
    });
  } catch (error) {
    if (!options.skipQuota) await releaseAiUsage(uid);
    console.error("NUBi AI request failed", {
      feature,
      provider: error.provider || providerName(config),
      model: error.model || "",
      status: error.status || 0,
      code: error.code || "",
    });
    await recordUsage(config, {
      uid, feature, sourceId,
      provider: error.provider || providerName(config),
      model: error.model || usableModel(options.model) ||
        usableModel(config.model) || DEFAULT_MODEL,
      status: "error",
      errorCode: String(error.status || error.code || "unknown"),
    });
    throw studentError(error);
  }

  const choice = (out.data.choices || [])[0] || {};
  const text = withoutThinking(choice.message && choice.message.content);
  const cutShort = choice.finish_reason === "length";

  await recordUsage(config, {
    uid, feature, sourceId,
    provider: out.provider,
    model: out.model,
    requestId: out.requestId || out.data.id || "",
    usage: out.data.usage,
    fallbackUsed: out.fallbackUsed,
    status: !text ? "empty" : cutShort ? "cut" : "ok",
  });

  if (options.meta && typeof options.meta === "object") {
    options.meta.model = out.model;
    options.meta.fallbackUsed = out.fallbackUsed;
    options.meta.usage = out.data.usage || {};
  }

  if (!text) {
    throw new HttpsError(
      "unavailable",
      cutShort
        ? "NUBi ran out of room for this answer. Please ask a shorter question."
        : "NUBi could not answer right now. Please try again.",
    );
  }

  return text;
}

async function generateText(who, prompt, limit = 1100, options = {}) {
  return runModel(who, prompt, limit, {...options, json: false});
}

async function generateJson(who, prompt, limit = 2500, options = {}) {
  const text = await runModel(who, prompt, limit, {...options, json: true});

  // Some models wrap JSON in ``` fences; take them off.
  const clean = text
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "");

  try {
    return JSON.parse(clean || "{}");
  } catch (_) {
    throw new HttpsError(
      "internal",
      "NUBi could not validate the AI response.",
    );
  }
}

//===================================================
// READING TEXT IN PICTURES AND SCANS (OCR)
//
// Google Cloud Vision, in the same Google Cloud project:
// no extra key, it uses the server's own account. It reads
// the file straight from Firebase Storage, so the file is
// never copied anywhere else.
//===================================================

class OcrUnavailable extends Error {}

async function googleToken() {
  const credential = admin.app().options.credential ||
    admin.credential.applicationDefault();
  const token = await credential.getAccessToken();
  return token.access_token;
}

async function visionApi(path, body) {
  const response = await fetch(`https://vision.googleapis.com/v1/${path}`, {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${await googleToken()}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(90000),
  });
  if (response.status === 403 || response.status === 401) {
    throw new OcrUnavailable("Cloud Vision API is not enabled or not allowed.");
  }
  if (!response.ok) {
    throw new Error(`OCR failed (${response.status})`);
  }
  return response.json();
}

function ocrError(result) {
  if (!result || !result.error) return null;
  return result.error.code === 7
    ? new OcrUnavailable("Cloud Vision cannot read this file.")
    : new Error(`OCR failed (${result.error.code})`);
}

// Text of one picture in Storage ("gs://bucket/path").
async function ocrImage(gsUri) {
  const data = await visionApi("images:annotate", {
    requests: [{
      image: {source: {gcsImageUri: gsUri}},
      features: [{type: "DOCUMENT_TEXT_DETECTION"}],
    }],
  });
  const result = (data.responses || [])[0] || {};
  const error = ocrError(result);
  if (error) throw error;
  return String((result.fullTextAnnotation && result.fullTextAnnotation.text) || "");
}

// Text of chosen PDF pages, five pages per request
// (the most Vision reads at once), three requests at a time.
async function ocrPdfPages(gsUri, pageNumbers) {
  const groups = [];
  for (let i = 0; i < pageNumbers.length; i += 5) {
    groups.push(pageNumbers.slice(i, i + 5));
  }
  const out = new Map();
  for (let i = 0; i < groups.length; i += 3) {
    await Promise.all(groups.slice(i, i + 3).map(async (pages) => {
      const data = await visionApi("files:annotate", {
        requests: [{
          inputConfig: {gcsSource: {uri: gsUri}, mimeType: "application/pdf"},
          features: [{type: "DOCUMENT_TEXT_DETECTION"}],
          pages,
        }],
      });
      const file = (data.responses || [])[0] || {};
      const error = ocrError(file);
      if (error) throw error;
      (file.responses || []).forEach((page, k) => {
        const n = (page.context && page.context.pageNumber) || pages[k];
        out.set(n, String((page.fullTextAnnotation && page.fullTextAnnotation.text) || ""));
      });
    }));
  }
  return out;
}

async function recordOcr(uid, sourceId, units) {
  const config = await aiConfig();
  const price = Number.isFinite(Number(config.ocrPagePriceUsd))
    ? Number(config.ocrPagePriceUsd) : DEFAULT_OCR_PAGE_PRICE;
  await recordUsage(config, {
    uid,
    feature: "ocr",
    sourceId,
    provider: "google-vision",
    model: "document-text-detection",
    units,
    costUsd: Number((units * price).toFixed(6)),
    status: "ok",
  });
}

// Server-authoritative XP with idempotent events.
async function grantXp(uid, eventId, kind, amount) {
  if (!Number.isInteger(amount) ||
      amount < 1 || amount > 200) {
    throw new Error("Invalid XP amount");
  }

  const eventRef = db.doc(
    `users/${uid}/xpEvents/${hash(eventId)}`,
  );
  const summaryRef = db.doc(
    `users/${uid}/xpSummary/current`,
  );
  const settingsRef = db.doc(
    `users/${uid}/nubiSettings/current`,
  );
  const memberRef = db.doc(`nubiMembership/${uid}`);

  const periodIds = periods();
  const rankRefs = periodIds.map((period) =>
    db.doc(
      `nubiRankings/${period}/players/${uid}`,
    ),
  );

  return db.runTransaction(async (tx) => {
    const refs = [
      eventRef,
      summaryRef,
      settingsRef,
      memberRef,
      userRef(uid),
      ...rankRefs,
    ];

    const docs = await Promise.all(
      refs.map((ref) => tx.get(ref)),
    );

    if (docs[0].exists) return 0;

    const old = docs[1].data() || {};
    const today = dayKey();
    const week = weekKey();
    const month = today.slice(0, 7);

    const daily = old.dayKey === today
      ? old.daily || 0 : 0;
    const weekly = old.weekKey === week
      ? old.weekly || 0 : 0;
    const monthly = old.monthKey === month
      ? old.monthly || 0 : 0;

    const allowed = Math.min(
      amount,
      MAX_DAILY_XP - daily,
    );

    if (allowed <= 0) return 0;

    tx.create(eventRef, {
      kind,
      amount: allowed,
      createdAt: now(),
    });

    tx.set(summaryRef, {
      lifetime: (old.lifetime || 0) + allowed,
      daily: daily + allowed,
      weekly: weekly + allowed,
      monthly: monthly + allowed,
      dayKey: today,
      weekKey: week,
      monthKey: month,
      updatedAt: now(),
    }, {merge: true});

    const publicOptIn =
      docs[2].data()?.leaderboardOptIn === true;
    const membership = docs[3].data() || {};
    const profile = docs[4].data() || {};

    if (publicOptIn &&
        membership.verified === true &&
        typeof membership.faculty === "string") {
      const displayName =
        stringValue(profile.fullName, 80) ||
        "NUBi Student";

      for (let i = 0; i < periodIds.length; i++) {
        const previous = docs[5 + i].data() || {};
        tx.set(rankRefs[i], {
          uid,
          displayName,
          faculty: membership.faculty,
          photoUrl: stringValue(
            profile.photoUrl, 500,
          ),
          xp: (previous.xp || 0) + allowed,
          updatedAt: now(),
        }, {merge: true});
      }
    }

    return allowed;
  });
}

module.exports = {
  admin,
  db,
  now,
  secret,
  callableOptions,
  userId,
  userRef,
  sourceRef,
  stringValue,
  hash,
  aiConfig,
  visionModel,
  generateText,
  generateJson,
  OcrUnavailable,
  ocrImage,
  ocrPdfPages,
  recordOcr,
  grantXp,
  XP,
  periods,
  cairoDay,
};
