const crypto = require("crypto");
const {HttpsError} = require("firebase-functions/v2/https");

/**
 * Stable account identifier shared with Flutter; not a secret or raw UID.
 * @param {string} uid Authenticated owner UID.
 * @return {string} Domain-separated SHA256 hexadecimal identifier.
 */
function playOwnerBinding(uid) {
  return crypto.createHash("sha256")
      .update(`suneha-play-owner-v1:${uid}`, "utf8").digest("hex");
}

/** Validate Google proof, never client-provided owner/account identifiers. */
function assertPurchaseOwnerBinding({uid, googlePurchase, indexedOwnerUid}) {
  if (indexedOwnerUid) {
    if (indexedOwnerUid !== uid) {
      throw new HttpsError("permission-denied",
          "This purchase is linked to another Suneha account.",
          {reason: "purchase-token-reused"});
    }
    // The existing server-owned index remains authority for legacy retries.
    return;
  }
  const identifiers = googlePurchase.externalAccountIdentifiers || {};
  const binding = identifiers.obfuscatedExternalAccountId;
  if (binding === undefined || binding === null || binding === "") {
    throw new HttpsError("failed-precondition",
        "This legacy purchase requires account ownership recovery. " +
        "Please contact support.",
        {reason: "purchase-owner-binding-required"});
  }
  if (binding !== playOwnerBinding(uid)) {
    throw new HttpsError("permission-denied",
        "This Google Play purchase does not belong to this Suneha account.",
        {reason: "purchase-owner-binding-mismatch"});
  }
}

module.exports = {playOwnerBinding, assertPurchaseOwnerBinding};
