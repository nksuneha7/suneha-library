/* eslint-disable require-jsdoc, max-len */

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const {getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {
  getFirestore,
  FieldValue,
} = require("firebase-admin/firestore");

if (getApps().length === 0) {
  initializeApp();
}

const {
  assertNotStudentAccountClaims,
  assertNotStudentProfileDocument,
} = require("./student_account_guard");

const db = getFirestore();

function makeUsername(number) {
  return `SUN${String(number).padStart(5, "0")}`;
}

exports.ensureOwnerUsername = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;

  if (!uid) {
    throw new HttpsError(
        "unauthenticated",
        "Please log in to continue.",
    );
  }

  await assertNotStudentAccountClaims({
    firebaseAuth: getAuth(),
    request,
    uid,
  });

  const ownerRef = db.collection("users").doc(uid);

  // Server-only assignment.
  // Isse retry par same SUN ID milegi.
  const assignmentRef = db
      .collection("owner_username_assignments")
      .doc(uid);

  const counterRef = db
      .collection("system_counters")
      .doc("owner_username");

  return db.runTransaction(async (transaction) => {
    await assertNotStudentProfileDocument(db, uid, transaction);

    // --------------------------------------------------
    // 1. Existing old owner ka username preserve karo.
    // --------------------------------------------------
    const ownerSnapshot =
        await transaction.get(ownerRef);

    if (ownerSnapshot.exists) {
      const ownerData = ownerSnapshot.data() || {};

      const existingUsername =
          typeof ownerData.username === "string" ?
            ownerData.username.trim() :
            "";

      if (existingUsername) {
        return {
          username: existingUsername,
          created: false,
        };
      }
    }

    // --------------------------------------------------
    // 2. New signup retry/resume check.
    // --------------------------------------------------
    const assignmentSnapshot =
        await transaction.get(assignmentRef);

    if (assignmentSnapshot.exists) {
      const assignmentData =
          assignmentSnapshot.data() || {};

      const existingUsername =
          typeof assignmentData.username === "string" ?
            assignmentData.username.trim() :
            "";

      if (existingUsername) {
        return {
          username: existingUsername,
          created: false,
        };
      }
    }

    // --------------------------------------------------
    // 3. Counter read.
    // --------------------------------------------------
    const counterSnapshot =
        await transaction.get(counterRef);

    let number = 0;

    if (counterSnapshot.exists) {
      const value =
          counterSnapshot.data().lastNumber;

      if (Number.isInteger(value) && value >= 0) {
        number = value;
      }
    }

    let username = "";
    let usernameLower = "";
    let loginRef = null;

    // --------------------------------------------------
    // 4. Next available SUN00001 find karo.
    // --------------------------------------------------
    for (let i = 0; i < 1000; i++) {
      number += 1;

      username = makeUsername(number);
      usernameLower = username.toLowerCase();

      const candidateRef = db
          .collection("login_index")
          .doc(usernameLower);

      const candidateSnapshot =
          await transaction.get(candidateRef);

      if (!candidateSnapshot.exists) {
        loginRef = candidateRef;
        break;
      }
    }

    if (loginRef === null) {
      throw new HttpsError(
          "resource-exhausted",
          "Could not generate a unique User ID.",
      );
    }

    // --------------------------------------------------
    // 5. Counter update.
    // --------------------------------------------------
    transaction.set(
        counterRef,
        {
          lastNumber: number,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {
          merge: true,
        },
    );

    // --------------------------------------------------
    // 6. UID -> SUN ID assignment save.
    //
    // IMPORTANT:
    // users/{uid} ko yahan create/update NAHI karna.
    // --------------------------------------------------
    transaction.set(
        assignmentRef,
        {
          uid: uid,
          username: username,
          usernameLower: usernameLower,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        },
        {
          merge: true,
        },
    );

    // Username reserve karo.
    transaction.create(
        loginRef,
        {
          uid: uid,
          ownerUid: uid,
          username: username,
          createdAt: FieldValue.serverTimestamp(),
        },
    );

    return {
      username: username,
      created: true,
    };
  });
});
