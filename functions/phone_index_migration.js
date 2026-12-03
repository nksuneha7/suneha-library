/* eslint-disable require-jsdoc, max-len */

const {FieldValue} = require("firebase-admin/firestore");
const {normalizePhone, phoneHash} = require("./phone_auth_functions")._test;

function maskPhone(phone) {
  return `${phone.substring(0, 3)}******${phone.substring(phone.length - 4)}`;
}

function buildMigrationPlan(owners) {
  const groups = new Map();
  let missingPhones = 0;
  let invalidPhones = 0;
  for (const owner of owners) {
    const raw = typeof owner.phone === "string" ? owner.phone.trim() : "";
    if (!raw) {
      missingPhones++;
      continue;
    }
    const canonicalPhone = normalizePhone(raw);
    if (!canonicalPhone) {
      invalidPhones++;
      continue;
    }
    const entries = groups.get(canonicalPhone) || [];
    entries.push({ownerUid: owner.uid, canonicalPhone});
    groups.set(canonicalPhone, entries);
  }
  const collisions = [];
  const eligible = [];
  for (const [canonicalPhone, entries] of groups.entries()) {
    if (entries.length > 1) {
      collisions.push({
        maskedPhone: maskPhone(canonicalPhone),
        ownerUids: entries.map((entry) => entry.ownerUid),
      });
    } else {
      eligible.push({
        ...entries[0],
        hash: phoneHash(canonicalPhone),
      });
    }
  }
  return {
    totalOwners: owners.length,
    validPhones: owners.length - missingPhones - invalidPhones,
    missingPhones,
    invalidPhones,
    uniqueCanonicalPhones: groups.size,
    collisionPhones: collisions.length,
    eligible,
    collisions,
  };
}

async function applyMigrationPlan(firestore, plan) {
  const result = {created: 0, existing: 0, conflicts: []};
  for (const entry of plan.eligible) {
    const outcome = await firestore.runTransaction(async (transaction) => {
      const indexRef = firestore.collection("auth_phone_index").doc(entry.hash);
      const assignmentRef = firestore.collection("auth_phone_assignments").doc(entry.ownerUid);
      const ownerRef = firestore.collection("users").doc(entry.ownerUid);
      const ownerSnapshot = await transaction.get(ownerRef);
      const snapshot = await transaction.get(indexRef);
      const assignmentSnapshot = await transaction.get(assignmentRef);
      const existingUid = snapshot.exists ?
        String(snapshot.data().ownerUid || "").trim() : "";
      const assignedHash = assignmentSnapshot.exists ?
        String(assignmentSnapshot.data().phoneHash || "").trim() : "";

      const currentOwnerPhone = ownerSnapshot.exists ?
        normalizePhone(ownerSnapshot.data().phone) : null;

      if (currentOwnerPhone !== entry.canonicalPhone) {
        return {
          conflict: {
            maskedPhone: maskPhone(entry.canonicalPhone),
            requestedOwnerUid: entry.ownerUid,
            existingOwnerUid: existingUid,
            reason: "owner-phone-changed",
          },
        };
      }
      if ((existingUid && existingUid !== entry.ownerUid) ||
          (assignedHash && assignedHash !== entry.hash)) {
        return {conflict: {
          maskedPhone: maskPhone(entry.canonicalPhone),
          requestedOwnerUid: entry.ownerUid,
          existingOwnerUid: existingUid,
        }};
      }
      const existed = existingUid === entry.ownerUid;
      if (!existed) {
        transaction.create(indexRef, {
          ownerUid: entry.ownerUid,
          version: 1,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      transaction.set(assignmentRef, {
        ownerUid: entry.ownerUid,
        phoneHash: entry.hash,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      transaction.set(ownerRef, {
        phoneNormalized: entry.canonicalPhone,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {existed};
    });
    if (outcome.conflict) result.conflicts.push(outcome.conflict);
    else if (outcome.existed) result.existing++;
    else result.created++;
  }
  return result;
}

module.exports = {maskPhone, buildMigrationPlan, applyMigrationPlan};
