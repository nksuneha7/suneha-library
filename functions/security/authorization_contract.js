/* eslint-disable require-jsdoc, max-len */
"use strict";

const VERSION = 1;
const ACTIONS = Object.freeze(["issue-session", "revoke-session", "revoke-device", "revoke-owner-sessions"]);
const SCOPES = Object.freeze(["renewal-only", "protected-read-only", "protected-write"]);
const SESSION_STATES = Object.freeze(["pending", "active", "revoked", "failed"]);

class AuthorizationError extends Error {
  constructor(code, reason) {
    super("Owner authorization failed.");
    this.name = "AuthorizationError";
    this.code = code;
    this.reason = reason;
  }
}

function fail(reason, code = "permission-denied") {
  throw new AuthorizationError(code, reason);
}

function exact(value, required, optional = []) {
  if (!value || Object.getPrototypeOf(value) !== Object.prototype ||
      required.some((key) => !Object.prototype.hasOwnProperty.call(value, key)) ||
      Object.keys(value).some((key) => !required.includes(key) && !optional.includes(key))) {
    fail("invalid-request", "invalid-argument");
  }
}

function identifier(value) {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{16,128}$/.test(value)) fail("invalid-identifier", "invalid-argument");
  return value;
}

function generation(value) {
  if (!Number.isSafeInteger(value) || value < 0 || value >= Number.MAX_SAFE_INTEGER) fail("invalid-generation");
  return value;
}

function millis(value) {
  const result = value instanceof Date ? value.getTime() :
    value && typeof value.toMillis === "function" ? value.toMillis() : NaN;
  return Number.isSafeInteger(result) ? result : NaN;
}

function subscriptionState(subscription, now) {
  const status = typeof subscription.status === "string" ? subscription.status.trim().toLowerCase() : "";
  const end = millis(subscription.endDate);
  if (["active", "trial"].includes(status) && end > now) return "active";
  if (["active", "trial", "expired"].includes(status) && Number.isFinite(end) && end <= now) return "expired";
  return "inactive";
}

// Mirrors device_functions.js purchased-snapshot semantics, never the live plan catalog.
// Explicit legacy integer <= 0 is unlimited; missing/malformed values never are.
function deviceLimit(subscription) {
  const snapshot = subscription.entitlementSnapshot;
  if (!snapshot || typeof snapshot !== "object") fail("missing-device-entitlement", "failed-precondition");
  const canonical = snapshot.limits && snapshot.limits.devices;
  if (canonical && typeof canonical === "object") {
    if (canonical.unlimited === true) return Infinity;
    if (Number.isSafeInteger(canonical.value) && canonical.value > 0) return canonical.value;
    fail("invalid-device-entitlement", "failed-precondition");
  }
  // A present but malformed canonical limit is not permission to fall back.
  if (snapshot.limits && Object.prototype.hasOwnProperty.call(snapshot.limits, "devices")) {
    fail("invalid-device-entitlement", "failed-precondition");
  }
  const legacy = Number.isInteger(snapshot.maxDevices) ? snapshot.maxDevices : snapshot.deviceLimit;
  if (!Number.isSafeInteger(legacy)) fail("missing-device-entitlement", "failed-precondition");
  return legacy <= 0 ? Infinity : legacy;
}

module.exports = {VERSION, ACTIONS, SCOPES, SESSION_STATES, AuthorizationError, fail, exact, identifier,
  generation, millis, subscriptionState, deviceLimit};
