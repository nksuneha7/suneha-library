/* eslint-disable require-jsdoc, max-len */
"use strict";

const {HttpsError} = require("firebase-functions/v2/https");

const STUDENT_OWNER_ACTION_DENIED_MESSAGE =
  "Student accounts cannot register or reserve Owner credentials.";

function normalizedRole(value) {
  return typeof value === "string" ? value.trim().toLowerCase() : "";
}

function denyStudentOwnerAction() {
  return new HttpsError(
      "permission-denied",
      STUDENT_OWNER_ACTION_DENIED_MESSAGE,
  );
}

async function assertNotStudentAccountClaims({firebaseAuth, request, uid}) {
  const tokenRole = normalizedRole(
      request && request.auth && request.auth.token && request.auth.token.role,
  );
  if (tokenRole === "student") {
    throw denyStudentOwnerAction();
  }

  if (firebaseAuth && typeof firebaseAuth.getUser === "function") {
    let userRecord = null;
    try {
      userRecord = await firebaseAuth.getUser(uid);
    } catch (error) {
      if (error && error.code === "auth/user-not-found") {
        userRecord = null;
      } else {
        throw error;
      }
    }
    const claimRole = normalizedRole(
        userRecord && userRecord.customClaims && userRecord.customClaims.role,
    );
    if (claimRole === "student") {
      throw denyStudentOwnerAction();
    }
  }
}

async function assertNotStudentProfileDocument(firestore, uid, transaction) {
  const profileRef = firestore.doc(`student_profiles/${uid}`);
  const profileSnapshot = await (transaction ?
    transaction.get(profileRef) :
    profileRef.get());
  if (profileSnapshot.exists) {
    throw denyStudentOwnerAction();
  }
}

module.exports = {
  STUDENT_OWNER_ACTION_DENIED_MESSAGE,
  assertNotStudentAccountClaims,
  assertNotStudentProfileDocument,
};
