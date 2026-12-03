/* eslint-disable require-jsdoc, max-len */
const {onMessagePublished} = require("firebase-functions/v2/pubsub");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const {HttpsError} = require("firebase-functions/v2/https");
const {getAndroidPublisher} = require("./play_android_publisher");
const {acquireFence, releaseFence, hashToken, reconcileIndexedPurchase} =
  require("./play_subscription_lifecycle");

const PACKAGE_NAME = "com.sunehalibrary.app";
const TOPIC = "suneha-play-billing-rtdn";

function notificationToken(payload) {
  if (!payload || payload.packageName !== PACKAGE_NAME || payload.testNotification ||
      payload.oneTimeProductNotification || payload.pendingRefundReviewNotification) return null;
  if (Boolean(payload.subscriptionNotification) === Boolean(payload.voidedPurchaseNotification)) return null;
  let token;
  if (payload.subscriptionNotification &&
      Number.isInteger(payload.subscriptionNotification.notificationType) &&
      payload.subscriptionNotification.notificationType > 0) {
    // Every subscription lifecycle type is a refresh hint, never entitlement proof.
    token = payload.subscriptionNotification.purchaseToken;
  } else if (payload.voidedPurchaseNotification &&
      payload.voidedPurchaseNotification.productType === 1) {
    token = payload.voidedPurchaseNotification.purchaseToken;
  }
  return typeof token === "string" && token.length >= 10 && token.length <= 4096 ? token : null;
}

async function processNotification({payload, db, queryGoogle, logger = console}) {
  const token = notificationToken(payload);
  if (!token) return {ignored: true};
  const hash = hashToken(token);
  const index = await db.collection("play_billing_purchases").doc(hash).get();
  if (!index.exists) {
    logger.warn("Google Play RTDN recovery needed: purchase is not indexed.", {purchaseTokenHash: hash});
    return {recoveryNeeded: true};
  }
  const ownerUid = index.data().ownerUid;
  const fence = await acquireFence(db, hash);
  try {
    const googlePurchase = await queryGoogle(token);
    return await reconcileIndexedPurchase({db, hash, googlePurchase, fence, expectedOwnerUid: ownerUid});
  } finally {
    try {
      await releaseFence(db, fence);
    } catch (_) {
      logger.warn("Google Play RTDN lease cleanup failed.");
    }
  }
}

function terminalReason(error) {
  // Only explicitly identified deterministic failures are terminal; unknown failures remain retryable.
  const reasons = new Set(["play-index-owner-mismatch", "play-linked-owner-mismatch",
    "play-subscription-owner-mismatch", "play-subscription-record-missing", "play-lifecycle-product-mismatch"]);
  if (error instanceof HttpsError && error.details && reasons.has(error.details.reason)) {
    return error.details.reason;
  }
  const status = error && error.response && error.response.status;
  if (status === 403) return "play-api-permission-recovery";
  // A 404 may be propagation/visibility lag; retain retries instead of assuming permanent token failure.
  if ([400, 410].includes(status)) return "play-api-purchase-recovery";
  return null;
}

async function recordRecovery({db, hash, reason, eventId}) {
  const ref = db.collection("play_billing_recovery").doc(`${hash}_${reason}`);
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    const previous = existing.exists ? existing.data() || {} : {};
    const now = FieldValue.serverTimestamp();
    tx.set(ref, {purchaseTokenHash: hash, reason, status: "needs-review",
      firstSeenAt: previous.firstSeenAt || now, lastSeenAt: now,
      occurrenceCount: (Number(previous.occurrenceCount) || 0) + 1,
      ...(typeof eventId === "string" ? {lastMessageId: eventId.substring(0, 256)} : {}),
    }, {merge: true});
  });
}

async function handleNotification(args) {
  try {
    return await processNotification(args);
  } catch (error) {
    const reason = terminalReason(error);
    const token = notificationToken(args.payload);
    if (reason && token) {
      const hash = hashToken(token);
      try {
        // Acknowledge a terminal failure only after durable, server-only escalation succeeds.
        await recordRecovery({db: args.db, hash, reason, eventId: args.eventId});
      } catch (_) {
        (args.logger || console).error("Google Play RTDN recovery persistence failed; retry required.",
            {purchaseTokenHash: hash, reason});
        throw new Error("Google Play RTDN recovery persistence failed; retry required.");
      }
      (args.logger || console).error("Google Play RTDN requires operator review.",
          {purchaseTokenHash: hash, reason});
      return {recoveryNeeded: true, terminal: true, reason};
    }
    // Never propagate a raw Google error (its request URL may contain the token).
    throw new Error("Google Play RTDN reconciliation failed; retry required.");
  }
}

const reconcileGooglePlaySubscriptionRtdn = onMessagePublished({
  topic: TOPIC,
  region: "us-central1",
  retry: true,
  timeoutSeconds: 120,
  serviceAccount: "suneha-play-billing@my123-99994.iam.gserviceaccount.com",
}, async (event) => {
  let payload;
  try {
    payload = event.data.message.json;
  } catch (_) {
    console.warn("Google Play RTDN ignored: malformed envelope.");
    return;
  }
  if (!notificationToken(payload)) return;
  const publisher = getAndroidPublisher();
  try {
    await handleNotification({payload, db: getFirestore(), eventId: event.id, queryGoogle: async (token) => {
      const result = await publisher.purchases.subscriptionsv2.get({
        packageName: PACKAGE_NAME, token,
      }, {timeout: 30000});
      return result.data || {};
    }});
  } catch (_) {
    // Google request errors can contain URLs with purchase tokens. Throw only a safe retry error.
    throw new Error("Google Play RTDN reconciliation failed; retry required.");
  }
});

module.exports = {reconcileGooglePlaySubscriptionRtdn, handleNotification, notificationToken, terminalReason};
