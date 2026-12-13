"use strict";

// Health reports from the LiveKit server must be signed
// with the LiveKit API secret. Run from functions: npm test

const test = require("node:test");
const assert = require("node:assert");
const crypto = require("node:crypto");
const {_validSignature} = require("../huddles");

test("only reports signed with the secret are accepted", () => {
  const body = Buffer.from(JSON.stringify({cpuPercent: 12, sentAtMs: 1}));
  const good = crypto.createHmac("sha256", "s3cret").update(body).digest("hex");
  assert.ok(_validSignature(body, `sha256=${good}`, "s3cret"));
  assert.ok(!_validSignature(body, `sha256=${good}`, "other"));
  assert.ok(!_validSignature(Buffer.from("{}"), `sha256=${good}`, "s3cret"));
  assert.ok(!_validSignature(body, "", "s3cret"));
});
