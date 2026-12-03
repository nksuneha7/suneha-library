/* eslint-disable require-jsdoc, max-len */
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");

const {assertOwnerNotBlocked} = require("./owner_account_guard");

const LIMIT_KEYS = [
  "activeStudents", "rooms", "totalSeats", "shifts", "devices",
  "expenseEntriesPerMonth", "feePaymentsPerMonth",
  "maxSeatsPerRoom", "maxSeatCreatePerOperation",
];

function isMap(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function trialData(planId, plan, now) {
  // Fail closed on malformed/unsupported configuration; never invent limits.
  const validLimits = isMap(plan.limits) && LIMIT_KEYS.every((key) => {
    const limit = plan.limits[key];
    return isMap(limit) && typeof limit.unlimited === "boolean" &&
      Number.isInteger(limit.value) &&
      (limit.unlimited ? limit.value === 0 : limit.value > 0);
  });
  if (plan.schemaVersion !== 3 || !Number.isInteger(plan.planVersion) ||
      plan.planVersion < 1 || !validLimits || !isMap(plan.features) ||
      !Object.values(plan.features).every((value) => typeof value === "boolean") ||
      (plan.fairUse !== undefined && !isMap(plan.fairUse)) ||
      !Number.isInteger(plan.trialDays) || plan.trialDays < 1 || plan.trialDays > 31) {
    throw new HttpsError("failed-precondition", "First-free plan configuration is invalid.");
  }
  const endDate = Timestamp.fromMillis(now.toMillis() + plan.trialDays * 86400000);
  const terms = {
    planId,
    planName: String(plan.name || planId),
    planType: "trial",
    status: "trial",
    billingCycle: "free",
    startDate: now,
    endDate,
    createdAt: now,
    updatedAt: now,
  };
  return {
    ...terms,
    isFirstFreePlan: true,
    isFreeTrial: true,
    assignedBy: "system",
    studentLimit: plan.limits.activeStudents.unlimited ? 0 : plan.limits.activeStudents.value,
    deviceLimit: plan.limits.devices.unlimited ? 0 : plan.limits.devices.value,
    features: plan.features,
    entitlementSnapshot: {
      ...terms,
      schemaVersion: plan.schemaVersion,
      planVersion: plan.planVersion,
      trialDays: plan.trialDays,
      limits: plan.limits,
      features: plan.features,
      fairUse: plan.fairUse || {},
    },
  };
}

async function initializeFirstFreeTrial(db, request) {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Please log in to continue.");
  if (request.data != null && (!isMap(request.data) || Object.keys(request.data).length)) {
    throw new HttpsError("invalid-argument", "Trial initialization accepts no client terms.");
  }
  const current = db.doc(`users/${uid}/subscription/current`);
  // Clients cannot read, replace, or delete this lifetime redemption marker.
  const redeemed = db.doc(`users/${uid}/internal/first_free_trial`);
  return db.runTransaction(async (transaction) => {
    await assertOwnerNotBlocked(db, uid, transaction);
    const existing = await transaction.get(current);
    const marker = await transaction.get(redeemed);
    if (existing.exists) {
      // A lost response or signup retry must not extend or replace any subscription.
      return {status: "already-initialized"};
    }
    if (marker.exists) {
      throw new HttpsError("failed-precondition", "The first-free trial has already been used.");
    }
    const candidates = await transaction.get(db.collection("plans")
        .where("isFirstFreePlan", "==", true));
    const plans = candidates.docs.filter((doc) => {
      const plan = doc.data();
      return plan.isActive === true && plan.planType === "trial";
    });
    if (!plans.length) return {status: "no-active-trial"};
    if (plans.length !== 1) {
      throw new HttpsError("failed-precondition", "Multiple active first-free plans are configured.");
    }
    const plan = plans[0];
    const data = trialData(plan.id, plan.data(), Timestamp.now());
    transaction.create(current, data);
    transaction.create(redeemed, {
      planId: plan.id,
      planVersion: data.entitlementSnapshot.planVersion,
      createdAt: data.createdAt,
    });
    return {status: "created"};
  });
}

exports.initializeFirstFreeTrial = initializeFirstFreeTrial;
exports.initializeFirstFreeSubscription = onCall((request) =>
  initializeFirstFreeTrial(getFirestore(), request));
