"use strict";

// Live Spaces rules: daily allowance, capacity, stage.
// Run from the functions folder: npm test

const test = require("node:test");
const assert = require("node:assert");
const R = require("../live_spaces_rules");

const config = R.configFrom({});
const MIN = R.MINUTE;

test("defaults match the agreed rules and bad values are ignored", () => {
  assert.equal(config.dailyRoomsPerUser, 3);
  assert.equal(config.maxActiveRooms, 2);
  assert.equal(config.maxSpeakers, 7);
  assert.equal(config.maxListeners, 100);
  assert.equal(config.maxMinutes, 60);
  assert.equal(config.emptyCloseMinutes, 5);
  assert.equal(config.warnMinutesBeforeEnd, 5);
  const odd = R.configFrom({maxSpeakers: -3, maxListeners: "200", maxMinutes: 9999, enabled: "yes"});
  assert.equal(odd.maxSpeakers, 7, "negative ignored");
  assert.equal(odd.maxListeners, 200, "numbers as text are fine");
  assert.equal(odd.maxMinutes, 60, "out of range ignored");
  assert.equal(odd.enabled, true);
});

test("3 rooms a UTC day; the 4th waits until 00:00 UTC", () => {
  const noon = Date.parse("2026-12-13T12:00:00Z");
  assert.equal(R.allowance(null, config, noon).remaining, 3);
  assert.equal(R.allowance({day: "2026-12-13", count: 2}, config, noon).remaining, 1);
  const full = R.allowance({day: "2026-12-13", count: 3}, config, noon);
  assert.equal(full.remaining, 0);
  assert.equal(new Date(full.resetsAtMs).toISOString(), "2026-12-14T00:00:00.000Z");
  // A new UTC day starts again, whatever was used yesterday.
  const nextDay = Date.parse("2026-12-14T00:00:01Z");
  assert.equal(R.allowance({day: "2026-12-13", count: 3}, config, nextDay).remaining, 3);
  // 01:30 in Cairo (UTC+2) is still the previous UTC day.
  assert.equal(R.utcDay(Date.parse("2026-12-14T01:30:00+02:00")), "2026-12-13");
});

test("new rooms wait when the server is full or busy; unknown health does not block", () => {
  const now = Date.parse("2026-12-13T12:00:00Z");
  const base = {activeRooms: 0, totalParticipants: 0, health: null, config, nowMs: now};
  assert.equal(R.capacityProblem(base), null);
  assert.equal(R.capacityProblem({...base, activeRooms: 2}), "rooms");
  const fresh = {reportedAtMs: now - MIN, cpuPercent: 20, ramPercent: 30, livekitUp: true};
  assert.equal(R.capacityProblem({...base, health: fresh}), null);
  assert.equal(R.capacityProblem({...base, health: {...fresh, cpuPercent: 85}}), "cpu");
  assert.equal(R.capacityProblem({...base, health: {...fresh, ramPercent: 90}}), "ram");
  assert.equal(R.capacityProblem({...base, health: {...fresh, livekitUp: false}}), "down");
  // A report from 10 minutes ago is ignored.
  assert.equal(R.capacityProblem({...base, health: {...fresh, cpuPercent: 99, reportedAtMs: now - 10 * MIN}}), null);
  assert.equal(R.capacityProblem({...base, config: R.configFrom({enabled: false})}), "disabled");
  const net = R.configFrom({maxNetworkMbps: 50});
  assert.equal(R.capacityProblem({...base, config: net, health: {...fresh, netInKbps: 20000, netOutKbps: 31000}}), "network");
});

test("7 people on the stage at most; moving within the stage is always fine", () => {
  assert.ok(R.stageHasRoom("listener", "speaker", 6, config));
  assert.ok(!R.stageHasRoom("listener", "speaker", 7, config), "an 8th speaker waits");
  assert.ok(!R.stageHasRoom("listener", "cohost", 7, config));
  assert.ok(R.stageHasRoom("speaker", "cohost", 7, config), "already on stage");
  assert.ok(R.stageHasRoom("speaker", "listener", 7, config), "stepping down");
});

test("admin settings: rooms live at once from 2 to 100, numbers kept in range", () => {
  const c = R.configUpdate({maxActiveRooms: 37, maxSpeakers: 7, enabled: true});
  assert.equal(c.maxActiveRooms, 37);
  assert.equal(R.configUpdate({maxActiveRooms: 500}).maxActiveRooms, 100, "above 100 becomes 100");
  assert.equal(R.configUpdate({maxActiveRooms: 1}).maxActiveRooms, 2, "below 2 becomes 2");
  assert.equal(R.configUpdate({maxActiveRooms: "abc"}).maxActiveRooms, 2, "not a number keeps the default");
  assert.equal(R.configUpdate({enabled: false}).enabled, false);
  assert.equal(R.configUpdate({hacker: 1}).hacker, undefined, "unknown settings are dropped");
  // What is saved is read back the same way by the server.
  assert.equal(R.configFrom(R.configUpdate({maxActiveRooms: 100})).maxActiveRooms, 100);
});
