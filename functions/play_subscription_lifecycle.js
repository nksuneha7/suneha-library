/* eslint-disable require-jsdoc, max-len */
const crypto = require("crypto");
const {HttpsError} = require("firebase-functions/v2/https");
const {FieldValue, Timestamp} = require("firebase-admin/firestore");

const LEASE_MS = 120000;
const entitled = new Set(["SUBSCRIPTION_STATE_ACTIVE",
  "SUBSCRIPTION_STATE_IN_GRACE_PERIOD", "SUBSCRIPTION_STATE_CANCELED"]);
const inactive = {
  SUBSCRIPTION_STATE_PENDING: "pending",
  SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED: "pending_purchase_canceled",
  SUBSCRIPTION_STATE_ON_HOLD: "on_hold",
  SUBSCRIPTION_STATE_PAUSED: "paused",
  SUBSCRIPTION_STATE_EXPIRED: "expired",
};
const hashToken = (token) => crypto.createHash("sha256").update(token).digest("hex");
const millis = (value) => value == null || value === "" ? NaN :
  (typeof value.toMillis === "function" ? value.toMillis() : new Date(value).getTime());
const retryError = () => new HttpsError("unavailable",
    "Google Play reconciliation is in progress. Please retry.",
    {reason: "play-reconciliation-retry"});

async function acquireFence(db, hash, now = Date.now) {
  const ref = db.collection("play_billing_reconciliation").doc(hash);
  const worker = crypto.randomUUID();
  return db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    const data = snapshot.exists ? snapshot.data() : {};
    if (data.worker && millis(data.expiresAt) > now()) throw retryError();
    const revision = (Number(data.revision) || 0) + 1;
    const expiresAt = now() + LEASE_MS;
    tx.set(ref, {worker, revision, expiresAt: Timestamp.fromMillis(expiresAt)}, {merge: true});
    return {ref, worker, revision};
  });
}

async function assertFence(tx, fence, now = Date.now) {
  const snapshot = await tx.get(fence.ref);
  const data = snapshot.exists ? snapshot.data() : {};
  if (data.worker !== fence.worker || data.revision !== fence.revision ||
      !(millis(data.expiresAt) > now())) throw retryError();
  return millis(data.expiresAt);
}

async function releaseFence(db, fence) {
  await db.runTransaction(async (tx) => {
    const snapshot = await tx.get(fence.ref);
    const data = snapshot.exists ? snapshot.data() : {};
    if (data.worker === fence.worker && data.revision === fence.revision) {
      tx.set(fence.ref, {worker: null, expiresAt: Timestamp.fromMillis(0)}, {merge: true});
    }
  });
}

function lifecycleState(purchase, productId, basePlanId, now = Date.now(), existingEndDate) {
  const state = purchase.subscriptionState;
  if (!entitled.has(state) && !Object.prototype.hasOwnProperty.call(inactive, state)) {
    throw new HttpsError("unavailable", "Google Play returned an unknown subscription state.");
  }
  const items = Array.isArray(purchase.lineItems) ? purchase.lineItems : [];
  const item = items.filter((line) => line && line.productId === productId &&
    line.offerDetails && line.offerDetails.basePlanId === basePlanId)
      .sort((a, b) => millis(b.expiryTime) - millis(a.expiryTime))[0];
  if (!item && items.length && items.every((line) => line && typeof line.productId === "string" &&
      line.productId && line.offerDetails && typeof line.offerDetails.basePlanId === "string" &&
      line.offerDetails.basePlanId)) {
    throw new HttpsError("permission-denied", "Google Play lifecycle product does not match the indexed purchase.",
        {reason: "play-lifecycle-product-mismatch"});
  }
  const pending = state === "SUBSCRIPTION_STATE_PENDING" || state === "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED";
  const expiry = item && item.expiryTime == null && pending ? existingEndDate : item && item.expiryTime;
  if (!item || !Number.isFinite(millis(expiry))) {
    // Google pending purchases can lack expiry; retain existing evidence, never invent a date.
    throw new HttpsError("unavailable", "Google Play returned incomplete subscription evidence.");
  }
  const endDate = new Date(millis(expiry));
  const status = entitled.has(state) ? (endDate.getTime() > now ? "active" : "expired") : inactive[state];
  return {status, subscriptionState: state, endDate,
    autoRenew: Boolean(item.autoRenewingPlan && item.autoRenewingPlan.autoRenewEnabled),
    orderId: item.latestSuccessfulOrderId || ""};
}

function transition(index, state, hash) {
  const fingerprint = hashToken(JSON.stringify([state.status, state.subscriptionState,
    state.endDate.toISOString(), state.autoRenew, state.orderId]));
  const changed = index.lifecycleFingerprint !== fingerprint;
  const revision = (Number(index.lifecycleRevision) || 0) + (changed ? 1 : 0);
  return {changed, fields: {lifecycleFingerprint: fingerprint, lifecycleRevision: revision},
    historyId: `play_lifecycle_${hashToken(`${hash}:${revision}:${fingerprint}`).substring(0, 40)}`};
}

function isCurrentPurchase(current, index, hash) {
  return current.assignedBy === "google_play" && current.subscriptionId === index.subscriptionId &&
    Boolean(current.googlePlay) && current.googlePlay.purchaseTokenHash === hash;
}

function assertNewPurchaseCanBecomeCurrent({current, currentIndex, uid, startDate, linkedHash, now = Date.now()}) {
  if (!current || Object.keys(current).length === 0) return;
  // Preserve the existing first-free -> paid conversion, not manual assignments with stale trial flags.
  if (current.assignedBy === "system" && current.planType === "trial" &&
      current.isFirstFreePlan === true && current.isFreeTrial === true) return;
  const reject = () => {
    throw new HttpsError("failed-precondition", "The current subscription requires verified replacement or support review.",
        {reason: "current-subscription-protected"});
  };
  if (current.assignedBy === "google_play") {
    const currentHash = current.googlePlay && current.googlePlay.purchaseTokenHash;
    if (!currentIndex || currentIndex.ownerUid !== uid || currentIndex.purchaseTokenHash !== currentHash ||
        !isCurrentPurchase(current, currentIndex, currentHash)) {
      throw new HttpsError("failed-precondition", "The current Google Play purchase requires ownership recovery.",
          {reason: "play-current-index-invalid"});
    }
    // Google proof + transaction-owned current index authorizes upgrades/downgrades, even with shorter expiry.
    if (linkedHash && linkedHash === currentHash) return;
    if (linkedHash) reject(); // A different chain is not proof that this current subscription was replaced.
  } else if (["active", "trial"].includes(current.status) && millis(current.endDate) > now) {
    reject(); // A purchase is not authorization to overwrite an active manual/admin assignment.
  }
  // Expiry length is not purchase chronology: an older annual token can expire later than a newer monthly token.
  const currentStart = Math.max(...[millis(current.startDate), millis(currentIndex && currentIndex.startDate)]
      .filter(Number.isFinite));
  if (!Number.isFinite(currentStart) || !(startDate.getTime() > currentStart)) reject();
}

async function reconcileIndexedPurchase({db, hash, googlePurchase, fence, expectedOwnerUid, now = Date.now}) {
  const purchaseRef = db.collection("play_billing_purchases").doc(hash);
  return db.runTransaction(async (tx) => {
    const fenceExpiry = await assertFence(tx, fence, now);
    const purchase = await tx.get(purchaseRef);
    if (!purchase.exists) throw retryError();
    const index = purchase.data();
    if (!index.ownerUid || index.ownerUid !== expectedOwnerUid ||
        index.purchaseTokenHash !== hash || !index.subscriptionId) {
      throw new HttpsError("permission-denied", "Indexed Google Play purchase ownership changed.",
          {reason: "play-index-owner-mismatch"});
    }
    const state = lifecycleState(googlePurchase, index.productId, index.basePlanId, now(), index.endDate);
    const linkedHash = googlePurchase.linkedPurchaseToken ? hashToken(googlePurchase.linkedPurchaseToken) : "";
    if (linkedHash) {
      const linked = await tx.get(db.collection("play_billing_purchases").doc(linkedHash));
      if (linked.exists && linked.data().ownerUid !== expectedOwnerUid) {
        throw new HttpsError("permission-denied", "Linked Google Play purchase ownership does not match.",
            {reason: "play-linked-owner-mismatch"});
      }
    }
    const currentRef = db.collection("users").doc(index.ownerUid).collection("subscription").doc("current");
    const globalRef = db.collection("subscriptions").doc(index.subscriptionId);
    const current = await tx.get(currentRef);
    const global = await tx.get(globalRef);
    if (!global.exists) {
      throw new HttpsError("failed-precondition", "Google Play subscription record requires recovery.",
          {reason: "play-subscription-record-missing"});
    }
    if (global.data().ownerUid !== index.ownerUid) {
      throw new HttpsError("permission-denied", "Google Play subscription ownership does not match.",
          {reason: "play-subscription-owner-mismatch"});
    }
    const change = transition(index, state, hash);
    if (!change.changed) return {state, changed: false};
    const updatedAt = FieldValue.serverTimestamp();
    const endDate = Timestamp.fromDate(state.endDate);
    const snapshot = {...index.entitlementSnapshot, status: state.status, endDate, updatedAt};
    const googlePlay = {...global.data().googlePlay,
      productId: index.productId, basePlanId: index.basePlanId, purchaseTokenHash: hash,
      subscriptionState: state.subscriptionState, orderId: state.orderId,
      acknowledgementState: googlePurchase.acknowledgementState || index.acknowledgementState || ""};
    const patch = {status: state.status, endDate, autoRenew: state.autoRenew,
      googlePlay, entitlementSnapshot: snapshot, updatedAt};
    if (now() >= fenceExpiry) throw retryError();
    tx.set(purchaseRef, {...change.fields, subscriptionState: state.subscriptionState,
      endDate, autoRenew: state.autoRenew, lastOrderId: state.orderId,
      entitlementSnapshot: snapshot, updatedAt}, {merge: true});
    tx.set(globalRef, {...patch, ownerUid: index.ownerUid}, {merge: true});
    if (current.exists && isCurrentPurchase(current.data(), index, hash)) {
      tx.set(currentRef, {status: state.status, endDate, googlePlay,
        entitlementSnapshot: snapshot, updatedAt}, {merge: true});
    }
    tx.set(db.collection("subscription_history").doc(change.historyId), {
      ...global.data(), ...patch, ownerUid: index.ownerUid,
      subscriptionId: index.subscriptionId, historyType: "google_play_lifecycle",
      lifecycleRevision: change.fields.lifecycleRevision, createdAt: updatedAt,
    });
    return {state, changed: true};
  });
}

module.exports = {acquireFence, assertFence, releaseFence, hashToken, lifecycleState,
  transition, isCurrentPurchase, assertNewPurchaseCanBecomeCurrent, reconcileIndexedPurchase, LEASE_MS};
