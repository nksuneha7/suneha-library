/* eslint-disable require-jsdoc, max-len */
"use strict";

const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {FieldValue, getFirestore} = require("firebase-admin/firestore");
const {HttpsError, onCall} = require("firebase-functions/v2/https");

if (getApps().length === 0) {
  initializeApp();
}

const OWNER_ADMIN_CONFLICT_MESSAGE =
  "This Google account is registered as a Library Owner/Admin. Please use a separate personal Google account for Suneha Student.";

function cleanText(value) {
  return typeof value === "string" ? value.trim() : "";
}

function normalizedRole(value) {
  return cleanText(value).toLowerCase();
}

function isOwnerOrAdminRole(role) {
  return role === "owner" || role === "super_admin";
}

function makeGlobalStudentCode(number) {
  return `SNH-${String(number).padStart(4, "0")}`;
}

function createRegisterOrVerifyStudentAccountHandler(dependencies) {
  const firestore = dependencies.firestore;
  const firebaseAuth = dependencies.firebaseAuth;

  return async (request) => {
    const uid = cleanText(request && request.auth && request.auth.uid);
    if (!uid) {
      throw new HttpsError(
          "unauthenticated",
          "Please log in to continue.",
      );
    }

    const token = (request.auth && request.auth.token) || {};
    if (isOwnerOrAdminRole(normalizedRole(token.role))) {
      throw new HttpsError(
          "permission-denied",
          OWNER_ADMIN_CONFLICT_MESSAGE,
      );
    }

    const userRecord = await firebaseAuth.getUser(uid);
    const existingClaims =
      userRecord &&
      userRecord.customClaims &&
      typeof userRecord.customClaims === "object" ?
        userRecord.customClaims :
        {};

    if (isOwnerOrAdminRole(normalizedRole(existingClaims.role))) {
      throw new HttpsError(
          "permission-denied",
          OWNER_ADMIN_CONFLICT_MESSAGE,
      );
    }

    const ownerRef = firestore.doc(`users/${uid}`);
    const superAdminRef = firestore.doc(`super_admins/${uid}`);
    const assignmentRef = firestore.doc(`owner_username_assignments/${uid}`);
    const phoneAssignmentRef = firestore.doc(`auth_phone_assignments/${uid}`);
    const profileRef = firestore.doc(`student_profiles/${uid}`);
    const counterRef = firestore.doc("system_counters/student_app_code");

    const result = await firestore.runTransaction(async (transaction) => {
      const [
        ownerSnapshot,
        superAdminSnapshot,
        assignmentSnapshot,
        phoneAssignmentSnapshot,
        profileSnapshot,
      ] = await Promise.all([
        transaction.get(ownerRef),
        transaction.get(superAdminRef),
        transaction.get(assignmentRef),
        transaction.get(phoneAssignmentRef),
        transaction.get(profileRef),
      ]);

      if (
        ownerSnapshot.exists ||
        superAdminSnapshot.exists ||
        assignmentSnapshot.exists ||
        phoneAssignmentSnapshot.exists
      ) {
        throw new HttpsError(
            "permission-denied",
            OWNER_ADMIN_CONFLICT_MESSAGE,
        );
      }

      const existingData =
        profileSnapshot.exists ? (profileSnapshot.data() || {}) : {};
      let globalStudentCode = cleanText(existingData.globalStudentCode);
      const created = !profileSnapshot.exists;

      if (!globalStudentCode) {
        const counterSnapshot = await transaction.get(counterRef);
        let lastNumber = 0;

        if (counterSnapshot.exists) {
          const rawValue =
            counterSnapshot.data() && counterSnapshot.data().lastNumber;
          if (Number.isInteger(rawValue) && rawValue >= 0) {
            lastNumber = rawValue;
          }
        }

        const nextNumber = lastNumber + 1;
        globalStudentCode = makeGlobalStudentCode(nextNumber);

        transaction.set(
            counterRef,
            {
              lastNumber: nextNumber,
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
      }

      const email =
        cleanText(userRecord && userRecord.email) ||
        cleanText(token.email) ||
        cleanText(existingData.email);
      const displayName =
        cleanText(existingData.displayName) ||
        cleanText(userRecord && userRecord.displayName) ||
        cleanText(token.name);
      const photoUrl =
        cleanText(existingData.photoUrl) ||
        cleanText(userRecord && userRecord.photoURL) ||
        cleanText(token.picture);

      const profilePayload = {
        studentUid: uid,
        globalStudentCode,
        role: "student",
        email,
        displayName,
        photoUrl,
        updatedAt: FieldValue.serverTimestamp(),
      };

      if (created || !existingData.createdAt) {
        profilePayload.createdAt = FieldValue.serverTimestamp();
      }

      transaction.set(profileRef, profilePayload, {merge: true});

      return {
        studentUid: uid,
        globalStudentCode,
        role: "student",
        email,
        displayName,
        photoUrl,
        created,
        linkedLibraryOwnerUid: cleanText(existingData.linkedLibraryOwnerUid),
        linkedLibraryCode: cleanText(existingData.linkedLibraryCode),
        linkedLibraryStudentCode: cleanText(
            existingData.linkedLibraryStudentCode,
        ),
      };
    });

    if (existingClaims.role !== "student") {
      await firebaseAuth.setCustomUserClaims(uid, {
        ...existingClaims,
        role: "student",
      });
    }

    return result;
  };
}

exports.registerOrVerifyStudentAccount = onCall(
    createRegisterOrVerifyStudentAccountHandler({
      firestore: getFirestore(),
      firebaseAuth: getAuth(),
    }),
);

exports._test = {
  OWNER_ADMIN_CONFLICT_MESSAGE,
  makeGlobalStudentCode,
  createRegisterOrVerifyStudentAccountHandler,
};
