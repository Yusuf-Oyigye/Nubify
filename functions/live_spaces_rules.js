"use strict";

//===================================================
// LIVE SPACES (NUB Huddles): THE RULES
//
// Pure logic, no Firebase, so it can be tested alone.
// Every number comes from platformConfig/liveSpaces in
// Firestore (edit it in the Firebase console; nothing
// needs rewriting). Missing or invalid values use the
// defaults below.
//
// Days are UTC calendar days ("2026-12-13"): the daily
// room allowance starts again at 00:00 UTC for everyone,
// whatever the phone's own clock or time zone says,
// because only the server's clock is used.
//===================================================

const MINUTE = 60 * 1000;

const DEFAULTS = Object.freeze({
  // Off switch for new rooms (rooms already live go on).
  enabled: true,
  // Rooms one person may start per UTC day.
  dailyRoomsPerUser: 3,
  // Rooms live at the same time on the whole server.
  maxActiveRooms: 2,
  // People who may speak at once (host and co-hosts count).
  maxSpeakers: 7,
  // Listeners per room.
  maxListeners: 100,
  // How long a room may last.
  maxMinutes: 60,
  // A room with nobody inside closes after this.
  emptyCloseMinutes: 5,
  // The room shows a warning this long before it ends.
  warnMinutesBeforeEnd: 5,
  // New rooms wait while the server is above these
  // (0 = not checked). These are safety margins to tune
  // after load testing, not promises about the server.
  maxCpuPercent: 70,
  maxRamPercent: 75,
  maxNetworkMbps: 0,
  maxTotalParticipants: 0,
  // Health reports older than this are treated as unknown.
  healthStaleMinutes: 5,
});

const LIMITS = {
  dailyRoomsPerUser: [1, 50],
  maxActiveRooms: [2, 100],
  maxSpeakers: [1, 50],
  maxListeners: [1, 5000],
  maxMinutes: [5, 600],
  emptyCloseMinutes: [1, 60],
  warnMinutesBeforeEnd: [1, 30],
  maxCpuPercent: [0, 100],
  maxRamPercent: [0, 100],
  maxNetworkMbps: [0, 100000],
  maxTotalParticipants: [0, 100000],
  healthStaleMinutes: [1, 60],
};

function configFrom(data) {
  const config = {...DEFAULTS};
  const d = data && typeof data === "object" ? data : {};
  if (typeof d.enabled === "boolean") config.enabled = d.enabled;
  for (const [key, [min, max]] of Object.entries(LIMITS)) {
    const v = Number(d[key]);
    if (Number.isFinite(v) && v >= min && v <= max) config[key] = Math.round(v);
  }
  return config;
}

// What an admin saves from the dashboard: every setting,
// numbers kept inside their allowed range (a number outside
// it is moved to the nearest end, not refused), on/off as
// given. Unknown keys are dropped.
function configUpdate(input) {
  const d = input && typeof input === "object" ? input : {};
  const config = {enabled: d.enabled !== false};
  for (const [key, [min, max]] of Object.entries(LIMITS)) {
    const v = Number(d[key]);
    config[key] = Number.isFinite(v) ? Math.min(max, Math.max(min, Math.round(v))) : DEFAULTS[key];
  }
  return config;
}

function utcDay(ms) {
  return new Date(ms).toISOString().slice(0, 10);
}

function nextUtcMidnight(ms) {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
}

// quota: users' huddleQuota/{uid} data ({day, count}).
function allowance(quota, config, nowMs) {
  const today = utcDay(nowMs);
  const used = quota && quota.day === today ? Math.max(0, Number(quota.count) || 0) : 0;
  const limit = config.dailyRoomsPerUser;
  return {
    day: today,
    used,
    limit,
    remaining: Math.max(0, limit - used),
    resetsAtMs: nextUtcMidnight(nowMs),
  };
}

// Why new rooms must wait right now, or null when they
// may start. Rooms already live are never affected.
// health: liveSpacesServer/health data (or null).
function capacityProblem({activeRooms, totalParticipants, health, config, nowMs}) {
  if (!config.enabled) return "disabled";
  if (activeRooms >= config.maxActiveRooms) return "rooms";
  if (config.maxTotalParticipants > 0 && totalParticipants >= config.maxTotalParticipants) {
    return "participants";
  }
  const at = health && health.reportedAtMs;
  const fresh = Number.isFinite(at) && nowMs - at <= config.healthStaleMinutes * MINUTE;
  if (fresh) {
    if (health.livekitUp === false) return "down";
    if (config.maxCpuPercent > 0 && health.cpuPercent >= config.maxCpuPercent) return "cpu";
    if (config.maxRamPercent > 0 && health.ramPercent >= config.maxRamPercent) return "ram";
    const mbps = ((Number(health.netInKbps) || 0) + (Number(health.netOutKbps) || 0)) / 1000;
    if (config.maxNetworkMbps > 0 && mbps >= config.maxNetworkMbps) return "network";
  }
  return null;
}

const STAGE_ROLES = ["host", "cohost", "speaker"];

function onStage(role) {
  return STAGE_ROLES.includes(role);
}

// May someone with [fromRole] move to [toRole] when
// [stageNow] people are on the stage?
function stageHasRoom(fromRole, toRole, stageNow, config) {
  if (!onStage(toRole) || onStage(fromRole)) return true;
  return stageNow < config.maxSpeakers;
}

module.exports = {
  MINUTE,
  DEFAULTS,
  LIMITS,
  STAGE_ROLES,
  configFrom,
  configUpdate,
  utcDay,
  nextUtcMidnight,
  allowance,
  capacityProblem,
  onStage,
  stageHasRoom,
};
