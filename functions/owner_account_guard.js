/* eslint-disable require-jsdoc */
const {HttpsError} = require("firebase-functions/v2/https");

async function assertOwnerNotBlocked(db, uid, transaction) {
  const ownerRef = db.doc(`users/${uid}`);
  const owner = await (transaction ?
    transaction.get(ownerRef) : ownerRef.get());
  // Signup may initialize the trial before the owner document exists.
  if (owner.exists && owner.data().status === "blocked") {
    throw new HttpsError(
        "permission-denied",
        "Your account is blocked. Please contact support.",
        {reason: "account-blocked"},
    );
  }
}

module.exports = {assertOwnerNotBlocked};
