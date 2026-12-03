/* eslint-disable require-jsdoc, max-len */
"use strict";
const {fail, exact} = require("./authorization_contract");

// INACTIVE: no export from functions/index.js. An ID token is obtained by the
// future server transport, NEVER from input.ownerUid or input.claims.
function createSessionRuntimeAdapter(service, {enabled = false} = {}) {
  return async function dispatch(verifiedBearerToken, request) {
    if (enabled !== true) fail("session-rollout-disabled", "failed-precondition");
    exact(request, ["operation", "input"]);
    const handle = await service.authenticate(verifiedBearerToken);
    switch (request.operation) {
      case "begin": return service.begin(handle, request.input);
      case "issue": return service.issueSession(handle, request.input);
      case "activate": return service.activateSession(handle, request.input);
      case "cancel": return service.cancelPendingSession(handle, request.input);
      case "authorize": {
        exact(request.input, ["capability"]);
        // Read-only introspection, not a client-selected privileged operation.
        const result = await service.authorize(handle, request.input.capability);
        return result;
      }
      default: fail("invalid-operation", "invalid-argument");
    }
  };
}

module.exports = {createSessionRuntimeAdapter};
