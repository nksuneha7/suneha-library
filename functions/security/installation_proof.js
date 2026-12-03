/* eslint-disable require-jsdoc, max-len */
"use strict";

const crypto = require("node:crypto");
const {VERSION, fail} = require("./authorization_contract");

function publicKey(encoded) {
  try {
    if (typeof encoded !== "string" || encoded.length > 256 || !/^[A-Za-z0-9_-]+$/.test(encoded)) throw new Error();
    const bytes = Buffer.from(encoded, "base64url");
    if (bytes.toString("base64url") !== encoded) throw new Error();
    const key = crypto.createPublicKey({key: bytes, format: "der", type: "spki"});
    if (key.asymmetricKeyType !== "ec" || key.asymmetricKeyDetails.namedCurve !== "prime256v1") throw new Error();
    const canonical = crypto.createPublicKey({key: key.export({format: "jwk"}), format: "jwk"})
        .export({format: "der", type: "spki"});
    if (!canonical.equals(bytes)) throw new Error();
    return {key, encoded, hash: crypto.createHash("sha256").update(bytes).digest("hex")};
  } catch (_) {
    fail("invalid-installation-key", "invalid-argument");
  }
}

function payload(record) {
  return Buffer.from(JSON.stringify([
    "suneha-owner-authorization", VERSION, record.projectId, record.ownerUid,
    record.action, record.operationId, record.id, record.nonce, record.keyHash,
    record.ownerGeneration, record.deviceGeneration, record.targetSessionId,
    record.issuedAtMs, record.expiresAtMs,
  ]), "utf8");
}

function verifyProof(record, signature) {
  try {
    const parsed = publicKey(record.publicKey);
    if (parsed.hash !== record.keyHash || typeof signature !== "string" || signature.length > 100 ||
        !/^[A-Za-z0-9_-]+$/.test(signature)) throw new Error();
    const bytes = Buffer.from(signature, "base64url");
    if (bytes.toString("base64url") !== signature) throw new Error();
    // Strict ECDSA DER, including minimally encoded positive R/S integers.
    if (bytes.length < 8 || bytes.length > 72 || bytes[0] !== 48 || bytes[1] !== bytes.length - 2) throw new Error();
    let position = 2;
    for (let index = 0; index < 2; index++) {
      if (bytes[position++] !== 2) throw new Error();
      const length = bytes[position++];
      if (length < 1 || length > 33 || position + length > bytes.length || (bytes[position] & 128) ||
          (length > 1 && bytes[position] === 0 && !(bytes[position + 1] & 128)) ||
          bytes.subarray(position, position + length).every((value) => value === 0)) throw new Error();
      position += length;
    }
    if (position !== bytes.length || !crypto.verify("sha256", payload(record), parsed.key, bytes)) throw new Error();
  } catch (_) {
    fail("invalid-installation-proof");
  }
}

module.exports = {publicKey, payload, verifyProof};
