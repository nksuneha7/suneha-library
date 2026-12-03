/* eslint-disable require-jsdoc, max-len */
"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {createSessionRuntimeAdapter} = require("../security/session_runtime_adapter");

function fixture() {
  const calls = [];
  const handle = Object.freeze({});
  const service = {authenticate: async (token) => {
    calls.push("authenticate");
    if (token !== "synthetic-verified-token") throw Object.assign(new Error("Rejected"), {code: "unauthenticated"});
    return handle;
  }};
  for (const operation of ["begin", "issueSession", "activateSession", "cancelPendingSession", "authorize"]) {
    service[operation] = async (actual, input) => {
      assert.equal(actual, handle); calls.push(operation); return input;
    };
  }
  return {calls, service, dispatch: createSessionRuntimeAdapter(service, {enabled: true})};
}

test("disabled default refuses even authenticated requests before backend access", async () => {
  const f = fixture();
  await assert.rejects(createSessionRuntimeAdapter(f.service)("synthetic-verified-token", {}),
      {code: "failed-precondition", reason: "session-rollout-disabled"});
  assert.deepEqual(f.calls, []);
});
for (const [operation, method] of [["begin", "begin"], ["issue", "issueSession"],
  ["activate", "activateSession"], ["cancel", "cancelPendingSession"], ["authorize", "authorize"]]) {
  test(`${operation} uses authenticated factory handle`, async () => {
    const f = fixture();
    await f.dispatch("synthetic-verified-token", {operation, input: operation === "authorize" ? {capability: "read"} : {}});
    assert.deepEqual(f.calls, ["authenticate", method]);
  });
}
for (const token of [null, "forged-token"]) {
  test(`unverified identity ${token} cannot dispatch`, async () => {
    const f = fixture();
    await assert.rejects(f.dispatch(token, {operation: "issue", input: {ownerUid: "forged"}}), {code: "unauthenticated"});
    assert.deepEqual(f.calls, ["authenticate"]);
  });
}
test("client supplied outer identity or claims rejected", async () => {
  const f = fixture();
  await assert.rejects(f.dispatch("synthetic-verified-token", {operation: "issue", input: {}, ownerUid: "forged"}),
      {code: "invalid-argument"});
});
test("historical direct-complete method is not exposed", async () => {
  const f = fixture();
  await assert.rejects(f.dispatch("synthetic-verified-token", {operation: "complete", input: {}}),
      {code: "invalid-argument"});
});
