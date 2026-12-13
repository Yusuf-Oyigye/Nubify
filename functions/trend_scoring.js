"use strict";

// ===================================================
// NUB TREND: SCORING (pure, no Firebase)
//
// Each topic keeps two decaying scores: fast (half-life
// 1 hour) and slow (half-life 8 hours). Each action adds
// weight; old weight fades smoothly, so there is no
// midnight reset. Repeated actions by the same person on
// the same topic count less and less (1, 1/4, 1/9 ...); a topic needs at
// least two different people and is fully counted from
// about three.
// ===================================================

const MINUTE = 60000;
const HOUR = 60 * MINUTE;
const HALF_FAST = HOUR;
const HALF_SLOW = 8 * HOUR;
const HALF_UNIQUE = 8 * HOUR;
const HALF_USER = 6 * HOUR;
const WEIGHTS = {post: 3, nubuzz: 3.5, quote: 3, repost: 2, comment: 2, reply: 2, like: 0.6};
const HASHTAG_BONUS = 1.2;
const TOP = 50;
const MIN_SCORE = 2.5;
const MIN_UNIQUE = 1.5;

function decay(value, fromMs, toMs, half) {
  if (!value) return 0;
  return value * Math.pow(0.5, Math.max(0, toMs - fromMs) / half);
}

function emptyState(key, atMs) {
  return {
    key,
    fast: 0,
    slow: 0,
    uniq: 0,
    t: atMs,
    contributors: {},
    variants: {},
    counts: {post: 0, nubuzz: 0, quote: 0, repost: 0, comment: 0, reply: 0, like: 0},
    firstAtMs: atMs,
    lastAtMs: atMs,
    rank: null,
    previousRank: null,
    rankChangedAtMs: 0,
    everTop: false,
    score: 0,
  };
}

// Adds one action to a topic's state.
function applyEvent(state, event, topic) {
  const t = event.atMs;
  const ref = Math.max(state.t || 0, t);
  const contributor = state.contributors[event.uid];
  const before = contributor ? decay(contributor.c, contributor.t, t, HALF_USER) : 0;
  // Anti-spam: the same person's repeated actions count
  // much less (1, 1/4, 1/9 ...), so one account can add at
  // most about 1.6 actions' worth to a topic.
  const factor = 1 / ((1 + before) * (1 + before));
  const weight = (WEIGHTS[event.type] || 1) * (topic.h ? HASHTAG_BONUS : 1) * factor;
  const newPerson = before < 0.25;

  state.fast = decay(state.fast, state.t, ref, HALF_FAST) + weight * Math.pow(0.5, (ref - t) / HALF_FAST);
  state.slow = decay(state.slow, state.t, ref, HALF_SLOW) + weight * Math.pow(0.5, (ref - t) / HALF_SLOW);
  state.uniq = decay(state.uniq, state.t, ref, HALF_UNIQUE) + (newPerson ? Math.pow(0.5, (ref - t) / HALF_UNIQUE) : 0);
  state.t = ref;
  state.contributors[event.uid] = {c: before + 1, t};
  state.counts[event.type] = (state.counts[event.type] || 0) + 1;
  if (event.type !== "like" && event.type !== "repost") {
    state.variants[topic.d] = (state.variants[topic.d] || 0) + 1;
  }
  if (topic.u) state.personUid = String(topic.u);
  state.lastAtMs = Math.max(state.lastAtMs || 0, t);
  state.firstAtMs = Math.min(state.firstAtMs || t, t);
}

// The score right now.
function scoreAt(state, nowMs) {
  const fast = decay(state.fast, state.t, nowMs, HALF_FAST);
  const slow = decay(state.slow, state.t, nowMs, HALF_SLOW);
  const uniq = decay(state.uniq, state.t, nowMs, HALF_UNIQUE);
  // Fully counted once about three people are involved.
  const diversity = Math.min(1, uniq / 3);
  const score = (slow + 1.5 * fast) * diversity;
  // Recent pace compared with its usual pace.
  const pace = slow > 0 ? (fast * (HALF_SLOW / HALF_FAST)) / slow : 0;
  const momentum = fast > 1 && pace > 1.5 ? "rising" : pace < 0.5 ? "falling" : "stable";
  return {fast, slow, uniq, score, momentum};
}

function trimState(state, nowMs) {
  for (const [uid, c] of Object.entries(state.contributors)) {
    if (decay(c.c, c.t, nowMs, HALF_USER) < 0.05) delete state.contributors[uid];
  }
  const entries = Object.entries(state.contributors);
  if (entries.length > 3000) {
    entries.sort((a, b) => b[1].t - a[1].t);
    state.contributors = Object.fromEntries(entries.slice(0, 3000));
  }
  const variants = Object.entries(state.variants).sort((a, b) => b[1] - a[1]).slice(0, 8);
  state.variants = Object.fromEntries(variants);
}

// Orders topics into the Top 50.
function rankStates(states, nowMs) {
  const scored = states.map((state) => ({state, ...scoreAt(state, nowMs)}));
  const eligible = scored
    .filter((s) => s.score >= MIN_SCORE && s.uniq >= MIN_UNIQUE)
    .sort((a, b) => b.score - a.score || b.state.lastAtMs - a.state.lastAtMs)
    .slice(0, TOP);
  const rankOf = new Map(eligible.map((s, i) => [s.state.key, i + 1]));
  for (const s of scored) {
    const rank = rankOf.get(s.state.key) || null;
    s.isNew = rank !== null && !s.state.everTop;
    if (rank !== s.state.rank) {
      s.state.previousRank = s.state.rank;
      s.state.rankChangedAtMs = nowMs;
      s.state.rank = rank;
    }
    if (rank !== null) s.state.everTop = true;
    s.state.previousScore = s.state.score || 0;
    s.state.score = s.score;
  }
  return scored;
}

module.exports = {MINUTE, HOUR, TOP, decay, emptyState, applyEvent, scoreAt, trimState, rankStates};
