/* eslint-disable require-jsdoc, max-len */

const crypto = require("crypto");

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const {
  getApps,
  initializeApp,
} = require("firebase-admin/app");

const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");


if (getApps().length === 0) {
  initializeApp();
}

const db = getFirestore();

const {assertOwnerNotBlocked} = require("./owner_account_guard");
const {assertPurchaseOwnerBinding} = require("./play_owner_binding");
const {acquireFence, assertFence, releaseFence, lifecycleState,
  transition, isCurrentPurchase, assertNewPurchaseCanBecomeCurrent, reconcileIndexedPurchase} =
  require("./play_subscription_lifecycle");
const {getAndroidPublisher} = require("./play_android_publisher");

/*
 * This must exactly match the Android package registered
 * in Google Play Console.
 */
const PACKAGE_NAME = "com.sunehalibrary.app";


const ENTITLED_STATES = new Set([
  "SUBSCRIPTION_STATE_ACTIVE",
  "SUBSCRIPTION_STATE_IN_GRACE_PERIOD",
  "SUBSCRIPTION_STATE_CANCELED",
]);


function requireAuth(request) {
  const uid =
    request &&
    request.auth &&
    request.auth.uid;

  if (!uid) {
    throw new HttpsError(
        "unauthenticated",
        "Please log in before purchasing.",
    );
  }

  return uid;
}


function cleanText(value) {
  return value == null ?
    "" :
    String(value).trim();
}


function safeMap(value) {
  if (
    !value ||
    typeof value !== "object" ||
    Array.isArray(value)
  ) {
    return {};
  }

  return value;
}


function positiveInt(value, fallback = 1) {
  const parsed = Number(value);

  if (
    Number.isInteger(parsed) &&
    parsed > 0
  ) {
    return parsed;
  }

  return fallback;
}


function nonNegativeInt(value) {
  const parsed = Number(value);

  if (
    Number.isInteger(parsed) &&
    parsed >= 0
  ) {
    return parsed;
  }

  return 0;
}


function tokenHash(token) {
  return crypto
      .createHash("sha256")
      .update(token)
      .digest("hex");
}


function validGoogleDate(value) {
  const text = cleanText(value);

  if (!text) {
    return null;
  }

  const date = new Date(text);

  if (Number.isNaN(date.getTime())) {
    return null;
  }

  return date;
}


function moneyValue(money) {
  if (
    !money ||
    typeof money !== "object"
  ) {
    return null;
  }

  const units =
    Number(money.units || 0);

  const nanos =
    Number(money.nanos || 0);

  if (
    !Number.isFinite(units) ||
    !Number.isFinite(nanos)
  ) {
    return null;
  }

  return units + (nanos / 1000000000);
}


function durationMonthsForCycle(
    billingCycle,
) {
  if (billingCycle === "sixMonths") {
    return 6;
  }

  if (billingCycle === "yearly") {
    return 12;
  }

  return 1;
}


function priceForCycle(
    planData,
    billingCycle,
) {
  const prices =
    safeMap(planData.prices);

  const monthlyRaw =
    prices.monthly != null ?
      prices.monthly :
      (
        planData.monthlyPrice != null ?
          planData.monthlyPrice :
          0
      );

  const sixMonthRaw =
    prices.sixMonth != null ?
      prices.sixMonth :
      (
        planData.sixMonthPrice != null ?
          planData.sixMonthPrice :
          0
      );

  const yearlyRaw =
    prices.yearly != null ?
      prices.yearly :
      (
        planData.yearlyPrice != null ?
          planData.yearlyPrice :
          0
      );

  const monthly = Number(monthlyRaw);
  const sixMonth = Number(sixMonthRaw);
  const yearly = Number(yearlyRaw);

  if (billingCycle === "sixMonths") {
    return Number.isFinite(sixMonth) ?
      sixMonth :
      0;
  }

  if (billingCycle === "yearly") {
    return Number.isFinite(yearly) ?
      yearly :
      0;
  }

  return Number.isFinite(monthly) ?
    monthly :
    0;
}


function billingCycleForBasePlan({
  planData,
  basePlanId,
  requireEnabled,
}) {
  const playBilling =
    safeMap(planData.playBilling);

  if (
    requireEnabled &&
    playBilling.enabled !== true
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Google Play Billing is disabled for this plan.",
        {
          reason: "play-billing-disabled",
        },
    );
  }

  if (
    cleanText(
        playBilling.monthlyBasePlanId,
    ) === basePlanId &&
    (
      !requireEnabled ||
      playBilling.monthlyEnabled === true
    )
  ) {
    return "monthly";
  }

  if (
    cleanText(
        playBilling.sixMonthBasePlanId,
    ) === basePlanId &&
    (
      !requireEnabled ||
      playBilling.sixMonthEnabled === true
    )
  ) {
    return "sixMonths";
  }

  if (
    cleanText(
        playBilling.yearlyBasePlanId,
    ) === basePlanId &&
    (
      !requireEnabled ||
      playBilling.yearlyEnabled === true
    )
  ) {
    return "yearly";
  }

  throw new HttpsError(
      "failed-precondition",
      "This Google Play base plan is not enabled in Suneha.",
      {
        reason: "base-plan-not-enabled",
        basePlanId,
      },
  );
}


function buildFreshEntitlementSnapshot({
  planId,
  planData,
  billingCycle,
  startDate,
  endDate,
}) {
  const limits =
    safeMap(planData.limits);


  const features =
    safeMap(planData.features);


  if (
    Object.keys(limits).length === 0
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Plan entitlement limits are missing.",
    );
  }

  return {
    planId,
    planName:
      cleanText(planData.name) || planId,

    planType:
      cleanText(planData.planType) ||
      "paid",

    schemaVersion:
      positiveInt(
          planData.schemaVersion,
          2,
      ),

    planVersion:
      positiveInt(
          planData.planVersion,
          1,
      ),

    status: "active",

    billingCycle,

    startDate:
      Timestamp.fromDate(startDate),

    endDate:
      Timestamp.fromDate(endDate),

    trialDays:
      nonNegativeInt(
          planData.trialDays,
      ),

    limits,

    features,

    fairUse:
      safeMap(planData.fairUse),

    createdAt:
      FieldValue.serverTimestamp(),

    updatedAt:
      FieldValue.serverTimestamp(),
  };
}


function refreshExistingSnapshot({
  existingSnapshot,
  billingCycle,
  startDate,
  endDate,
}) {
  const snapshot =
    safeMap(existingSnapshot);

  const limits =
    safeMap(snapshot.limits);


  if (
    !cleanText(snapshot.planId) ||
    Object.keys(limits).length === 0
  ) {
    return null;
  }

  /*
   * IMPORTANT:
   *
   * Limits, features and planVersion remain
   * from the originally purchased snapshot.
   *
   * Only subscription lifecycle dates/status
   * are refreshed.
   */
  return {
    ...snapshot,

    status: "active",

    billingCycle,

    startDate:
      Timestamp.fromDate(startDate),

    endDate:
      Timestamp.fromDate(endDate),

    updatedAt:
      FieldValue.serverTimestamp(),
  };
}


async function verifyWithGoogle({
  purchaseToken,
}) {
  try {
    const response =
      await getAndroidPublisher()
          .purchases
          .subscriptionsv2
          .get({
            packageName: PACKAGE_NAME,
            token: purchaseToken,
          });

    return response.data || {};
  } catch (error) {
    const status =
      error &&
      error.response &&
      error.response.status;

    console.error(
        "Google Play verification failed:",
        status,
        "subscriptionsv2.get",
    );

    if (
      status === 400 ||
      status === 404 ||
      status === 410
    ) {
      throw new HttpsError(
          "invalid-argument",
          "Google Play purchase could not be verified.",
          {
            reason: "invalid-purchase-token",
          },
      );
    }

    if (status === 403) {
      throw new HttpsError(
          "failed-precondition",
          "Google Play Developer API permission is not configured.",
          {
            reason: "play-api-permission",
          },
      );
    }

    throw new HttpsError(
        "unavailable",
        "Google Play verification is temporarily unavailable.",
        {
          reason: "play-verification-unavailable",
        },
    );
  }
}


async function readGoogleOrder({
  orderId,
  purchaseToken,
}) {
  if (!orderId) {
    return null;
  }

  try {
    const response =
      await getAndroidPublisher().orders.get({
        packageName: PACKAGE_NAME,
        orderId,
      });

    const order =
      response.data || {};

    const returnedToken =
      cleanText(order.purchaseToken);

    if (
      returnedToken &&
      returnedToken !== purchaseToken
    ) {
      throw new HttpsError(
          "permission-denied",
          "Google Play order does not match this purchase.",
      );
    }

    return {
      orderId:
        cleanText(order.orderId) ||
        orderId,

      state:
        cleanText(order.state),

      amount:
        moneyValue(order.total),

      currencyCode:
        cleanText(
            order.total &&
            order.total.currencyCode,
        ),

      createTime:
        validGoogleDate(
            order.createTime,
        ),

      tax:
        moneyValue(order.tax),

      regionCode:
        cleanText(
            order.buyerAddress &&
            order.buyerAddress.buyerCountry,
        ),
    };
  } catch (error) {
    if (error instanceof HttpsError) {
      throw error;
    }

    console.error(
        "Google Play order read failed:",
        orderId,
        error && error.message,
    );

    /*
     * Order details are useful for accounting,
     * but subscription verification remains
     * authoritative through subscriptionsv2.
     */
    return null;
  }
}


async function acknowledgeIfRequired({
  purchaseToken,
  productId,
  acknowledgementState,
}) {
  if (
    acknowledgementState !==
    "ACKNOWLEDGEMENT_STATE_PENDING"
  ) {
    return;
  }

  try {
    await getAndroidPublisher()
        .purchases
        .subscriptions
        .acknowledge({
          packageName: PACKAGE_NAME,
          subscriptionId: productId,
          token: purchaseToken,
          requestBody: {},
        });
  } catch (error) {
    console.error(
        "Google Play acknowledge failed:",
        error && error.message,
    );

    throw new HttpsError(
        "unavailable",
        "Purchase was verified but Google Play acknowledgement failed. Please retry.",
        {
          reason: "acknowledgement-failed",
        },
    );
  }
}


const verifyGooglePlaySubscription =
  onCall(
      {
        serviceAccount:
          "suneha-play-billing@my123-99994.iam.gserviceaccount.com",
      },
      async (request) => {
        const uid =
      requireAuth(request);
        await assertOwnerNotBlocked(db, uid);

        const productId =
      cleanText(
          request.data &&
          request.data.productId,
      );

        const purchaseToken =
      cleanText(
          request.data &&
          request.data.purchaseToken,
      );

        if (!productId) {
          throw new HttpsError(
              "invalid-argument",
              "Google Play Product ID is required.",
          );
        }

        if (
          purchaseToken.length < 10 ||
      purchaseToken.length > 4096
        ) {
          throw new HttpsError(
              "invalid-argument",
              "Google Play purchase token is invalid.",
          );
        }

        const purchaseHash = tokenHash(purchaseToken);
        const purchaseRef = db.collection("play_billing_purchases").doc(purchaseHash);
        const preflight = await purchaseRef.get();
        const indexed = preflight.exists ? preflight.data() || {} : {};
        if (preflight.exists && indexed.ownerUid !== uid) {
          throw new HttpsError("permission-denied",
              "This Google Play purchase is already linked to another Suneha account.",
              {reason: "purchase-token-reused"});
        }
        if (preflight.exists && indexed.productId !== productId) {
          throw new HttpsError("permission-denied", "Purchased Google Play product does not match the selected plan.",
              {reason: "product-mismatch"});
        }
        const fence = await acquireFence(db, purchaseHash);
        // Preserve the existing verifier body's formatting inside the new lease scope.
        /* eslint-disable indent */
        try {
        /*
     * 1. Verify directly with Google.
     */
        const googlePurchase =
      await verifyWithGoogle({
        purchaseToken,
      });

        const subscriptionState =
      cleanText(
          googlePurchase.subscriptionState,
      );

        // Negative evidence for a known token must reconcile before returning rejection.
        if (preflight.exists) {
          assertPurchaseOwnerBinding({uid, googlePurchase, indexedOwnerUid: indexed.ownerUid});
          const state = lifecycleState(googlePurchase, indexed.productId, indexed.basePlanId, Date.now(), indexed.endDate);
          if (state.status !== "active") {
            await reconcileIndexedPurchase({db, hash: purchaseHash, googlePurchase, fence, expectedOwnerUid: uid});
            throw new HttpsError("failed-precondition", "Google Play subscription is not currently entitled.",
                {reason: "subscription-not-entitled", subscriptionState});
          }
        }

        if (
          !ENTITLED_STATES.has(
              subscriptionState,
          )
        ) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play subscription is not currently entitled.",
              {
                reason: "subscription-not-entitled",
                subscriptionState,
              },
          );
        }


        /*
     * 2. Find the matching purchased line item.
     */
        const lineItems =
      Array.isArray(
          googlePurchase.lineItems,
      ) ?
        googlePurchase.lineItems :
        [];

        const matchingItems =
      lineItems
          .filter(
              (item) =>
                cleanText(
                    item &&
                    item.productId,
                ) === productId,
          )
          .sort((a, b) => {
            const aDate =
              validGoogleDate(
                  a && a.expiryTime,
              );

            const bDate =
              validGoogleDate(
                  b && b.expiryTime,
              );

            return (
              (bDate ? bDate.getTime() : 0) -
              (aDate ? aDate.getTime() : 0)
            );
          });

        if (matchingItems.length === 0) {
          throw new HttpsError(
              "permission-denied",
              "Purchased Google Play product does not match the selected plan.",
              {
                reason: "product-mismatch",
              },
          );
        }

        const lineItem =
      matchingItems[0];

        const basePlanId =
      cleanText(
          lineItem &&
          lineItem.offerDetails &&
          lineItem.offerDetails.basePlanId,
      );

        const offerId =
      cleanText(
          lineItem &&
          lineItem.offerDetails &&
          lineItem.offerDetails.offerId,
      );

        if (!basePlanId) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play Base Plan ID is missing.",
          );
        }

        const startDate =
      validGoogleDate(
          googlePurchase.startTime,
      );

        const endDate =
      validGoogleDate(
          lineItem.expiryTime,
      );

        if (!startDate || !endDate) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play subscription dates are invalid.",
          );
        }

        if (
          endDate.getTime() <= Date.now()
        ) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play subscription has expired.",
              {
                reason: "subscription-expired",
              },
          );
        }


        /*
     * Check whether this token has already
     * been processed.
     */
        const existingPurchaseSnapshot =
      await purchaseRef.get();

        const existingPurchaseData =
      existingPurchaseSnapshot.exists ?
        existingPurchaseSnapshot.data() || {} :
        {};


        if (
          existingPurchaseSnapshot.exists &&
      cleanText(
          existingPurchaseData.ownerUid,
      ) !== uid
        ) {
          throw new HttpsError(
              "permission-denied",
              "This Google Play purchase is already linked to another Suneha account.",
              {
                reason: "purchase-token-reused",
              },
          );
        }


        assertPurchaseOwnerBinding({
          uid,
          googlePurchase,
          indexedOwnerUid: cleanText(existingPurchaseData.ownerUid),
        });

        let planId =
      cleanText(
          existingPurchaseData.planId,
      );

        /*
     * New purchase:
     * map Google Product ID to Super Admin plan.
     */
        if (!planId) {
          const planQuery =
        await db
            .collection("plans")
            .where(
                "playBilling.productId",
                "==",
                productId,
            )
            .limit(3)
            .get();

          const validPlans =
        planQuery.docs.filter((doc) => {
          const data =
            doc.data() || {};

          const playBilling =
            safeMap(
                data.playBilling,
            );

          return (
            data.isActive !== false &&
            playBilling.enabled === true
          );
        });

          if (validPlans.length === 0) {
            throw new HttpsError(
                "failed-precondition",
                "No active Suneha plan is mapped to this Google Play product.",
                {
                  reason: "plan-not-mapped",
                },
            );
          }

          if (validPlans.length > 1) {
            throw new HttpsError(
                "failed-precondition",
                "More than one active Suneha plan uses this Google Play Product ID.",
                {
                  reason: "duplicate-product-mapping",
                },
            );
          }

          planId =
        validPlans[0].id;
        }


        const planRef =
      db
          .collection("plans")
          .doc(planId);

        const userRef =
      db
          .collection("users")
          .doc(uid);

        const userSubscriptionRef =
      userRef
          .collection("subscription")
          .doc("current");

        const subscriptionRef =
      db
          .collection("subscriptions")
          .doc(
              `play_${purchaseHash.substring(0, 40)}`,
          );

        const historyId =
      tokenHash(
          `${purchaseHash}:${endDate.toISOString()}`,
      );

        const historyRef =
      db
          .collection(
              "subscription_history",
          )
          .doc(
              `play_${historyId.substring(0, 40)}`,
          );


        const linkedPurchaseToken =
      cleanText(
          googlePurchase.linkedPurchaseToken,
      );

        const linkedHash =
      linkedPurchaseToken ?
        tokenHash(linkedPurchaseToken) :
        "";

        const linkedPurchaseRef =
      linkedHash ?
        db
            .collection(
                "play_billing_purchases",
            )
            .doc(linkedHash) :
        null;


        const latestOrderId =
      cleanText(
          lineItem.latestSuccessfulOrderId,
      );

        const orderInfo =
      await readGoogleOrder({
        orderId: latestOrderId,
        purchaseToken,
      });


        let transactionResult;

        await db.runTransaction(
            async (transaction) => {
              const fenceExpiry = await assertFence(transaction, fence);
              await assertOwnerNotBlocked(db, uid, transaction);
              /*
           * All reads first.
           */
              const purchaseSnapshot =
            await transaction.get(
                purchaseRef,
            );

              const planSnapshot =
            await transaction.get(
                planRef,
            );

              const userSnapshot =
            await transaction.get(
                userRef,
            );

              const currentSubscriptionSnapshot =
            await transaction.get(
                userSubscriptionRef,
            );

              let linkedSnapshot = null;

              if (linkedPurchaseRef) {
                linkedSnapshot =
              await transaction.get(
                  linkedPurchaseRef,
              );
              }


              if (!planSnapshot.exists) {
                throw new HttpsError(
                    "failed-precondition",
                    "Selected Suneha plan no longer exists.",
                );
              }

              const latestPurchaseData =
            purchaseSnapshot.exists ?
              purchaseSnapshot.data() || {} :
              {};

              const lifecycle = lifecycleState(googlePurchase, productId, basePlanId);
              if (lifecycle.status !== "active") {
                // Expiry may pass while other verification work is running. Retry with fresh evidence.
                throw new HttpsError("unavailable", "Google Play verification must be refreshed.");
              }
              const lifecycleChange = transition(latestPurchaseData, lifecycle, purchaseHash);

              if (
                purchaseSnapshot.exists &&
            cleanText(
                latestPurchaseData.ownerUid,
            ) !== uid
              ) {
                throw new HttpsError(
                    "permission-denied",
                    "This purchase is linked to another Suneha account.",
                    {
                      reason:
                    "purchase-token-reused",
                    },
                );
              }


              // Recheck against transaction-authoritative ownership on retries.
              assertPurchaseOwnerBinding({
                uid,
                googlePurchase,
                indexedOwnerUid: cleanText(latestPurchaseData.ownerUid),
              });

              if (
                linkedSnapshot &&
            linkedSnapshot.exists
              ) {
                const linkedData =
             linkedSnapshot.data() || {};

                const linkedOwnerUid =
             cleanText(
                 linkedData.ownerUid,
             );

                if (
                  linkedOwnerUid &&
              linkedOwnerUid !== uid
                ) {
                  throw new HttpsError(
                      "permission-denied",
                      "Linked Google Play subscription belongs to another Suneha account.",
                      {
                        reason:
                      "linked-token-owner-mismatch",
                      },
                  );
                }
              }


              const planData =
            planSnapshot.data() || {};

              const playBilling =
            safeMap(
                planData.playBilling,
            );


              let billingCycle;

              if (purchaseSnapshot.exists) {
                /*
             * Existing purchase/renewal:
             * preserve originally purchased
             * plan relationship even if Admin
             * later edits the plan.
             */
                if (
                  cleanText(
                      latestPurchaseData.productId,
                  ) !== productId
                ) {
                  throw new HttpsError(
                      "permission-denied",
                      "Stored purchase does not match Google Play.",
                  );
                }

                if (
                  cleanText(
                      latestPurchaseData.basePlanId,
                  ) !== basePlanId
                ) {
                  throw new HttpsError(
                      "permission-denied",
                      "Stored base plan does not match Google Play.",
                  );
                }

                billingCycle =
              cleanText(
                  latestPurchaseData.billingCycle,
              );

                if (!billingCycle) {
                  billingCycle =
                billingCycleForBasePlan({
                  planData,
                  basePlanId,
                  requireEnabled: false,
                });
                }
              } else {
                /*
             * Brand-new purchase:
             * current Super Admin configuration
             * is authoritative.
             */
                if (planData.isActive === false) {
                  throw new HttpsError(
                      "failed-precondition",
                      "This Suneha plan is inactive.",
                      {
                        reason: "plan-inactive",
                      },
                  );
                }

                if (
                  playBilling.enabled !== true
                ) {
                  throw new HttpsError(
                      "failed-precondition",
                      "Google Play Billing is disabled for this plan.",
                  );
                }

                if (
                  cleanText(
                      playBilling.productId,
                  ) !== productId
                ) {
                  throw new HttpsError(
                      "permission-denied",
                      "Google Play Product ID does not match the Suneha plan.",
                  );
                }

                billingCycle =
              billingCycleForBasePlan({
                planData,
                basePlanId,
                requireEnabled: true,
              });
              }


              if (!purchaseSnapshot.exists) {
                const current = currentSubscriptionSnapshot.exists ? currentSubscriptionSnapshot.data() || {} : {};
                const currentHash = cleanText(safeMap(current.googlePlay).purchaseTokenHash);
                let currentIndex = null;
                if (current.assignedBy === "google_play" && currentHash) {
                  const currentIndexSnapshot = currentHash === linkedHash ? linkedSnapshot :
                    await transaction.get(db.collection("play_billing_purchases").doc(currentHash));
                  currentIndex = currentIndexSnapshot && currentIndexSnapshot.exists ? currentIndexSnapshot.data() : null;
                }
                assertNewPurchaseCanBecomeCurrent({current, currentIndex, uid, startDate, linkedHash});
              }


              let entitlementSnapshot =
            refreshExistingSnapshot({
              existingSnapshot:
                latestPurchaseData
                    .entitlementSnapshot,
              billingCycle,
              startDate,
              endDate,
            });

              if (!entitlementSnapshot) {
                entitlementSnapshot =
              buildFreshEntitlementSnapshot({
                planId,
                planData,
                billingCycle,
                startDate,
                endDate,
              });
              }


              const studentLimit =
           nonNegativeInt(
               planData.studentLimit != null ?
                 planData.studentLimit :
                 planData.maxActiveStudents,
           );

              const deviceLimit =
           nonNegativeInt(
               planData.deviceLimit != null ?
                 planData.deviceLimit :
                 planData.maxDevices,
           );

              const features =
            safeMap(
                entitlementSnapshot.features,
            );

              const userData =
            userSnapshot.exists ?
              userSnapshot.data() || {} :
              {};

              const listedAmount =
            priceForCycle(
                planData,
                billingCycle,
            );

              const paidAmount =
            orderInfo &&
            orderInfo.amount != null ?
              orderInfo.amount :
              listedAmount;

              const isAutoRenewing =
            safeMap(
                lineItem.autoRenewingPlan,
            ).autoRenewEnabled === true;


              const subscriptionData = {
                ownerUid: uid,

                libraryId:
              cleanText(
                  userData.libraryId,
              ) ||
              "default_library",

                libraryName:
              cleanText(
                  userData.libraryName,
              ),

                planId,

                planName:
              cleanText(
                  entitlementSnapshot.planName,
              ) ||
              cleanText(planData.name) ||
              planId,

                studentLimit,

                deviceLimit,

                features,

                duration:
              billingCycle,

                durationMonths:
              durationMonthsForCycle(
                  billingCycle,
              ),

                renewalType:
              "google_play",

                amount:
              listedAmount,

                discount:
              Math.max(
                  0,
                  listedAmount - paidAmount,
              ),

                finalAmount:
              paidAmount,

                paymentMethod:
              "google_play",

                transactionId:
              latestOrderId,

                startDate:
              Timestamp.fromDate(
                  startDate,
              ),

                endDate:
              Timestamp.fromDate(
                  endDate,
              ),

                bonusDays: 0,

                autoRenew:
              isAutoRenewing,

                status:
              "active",

                paymentStatus:
              paidAmount <= 0 ?
                "free" :
                "paid",

                createdBy:
              "google_play",

                approvedBy:
              "google_play",

                entitlementSnapshot,

                googlePlay: {
                  productId,
                  basePlanId,
                  offerId,
                  purchaseTokenHash:
                purchaseHash,
                  orderId:
                latestOrderId,
                  subscriptionState,
                  acknowledgementState:
                cleanText(
                    googlePurchase
                        .acknowledgementState,
                ),
                  linkedPurchaseTokenHash:
                linkedHash,
                  testPurchase:
                Boolean(
                    googlePurchase
                        .testPurchase,
                ),
                  regionCode:
                cleanText(
                    googlePurchase
                        .regionCode,
                ),
                },

                updatedAt:
              FieldValue
                  .serverTimestamp(),
              };

              if (!purchaseSnapshot.exists) {
                subscriptionData.createdAt =
              FieldValue
                  .serverTimestamp();
              }


              /*
           * Global subscription record.
           */
              if (Date.now() >= fenceExpiry) {
                throw new HttpsError("unavailable", "Google Play verification must be refreshed.");
              }
              transaction.set(
                  subscriptionRef,
                  subscriptionData,
                  {
                    merge: true,
                  },
              );


              /*
           * Authoritative owner subscription.
           */
              if (!purchaseSnapshot.exists || isCurrentPurchase(
                  currentSubscriptionSnapshot.exists ? currentSubscriptionSnapshot.data() || {} : {},
                  latestPurchaseData, purchaseHash)) {
                transaction.set(
                  userSubscriptionRef,
                  {
                    subscriptionId:
                  subscriptionRef.id,

                    planId,

                    planName:
                  subscriptionData.planName,

                    status:
                  "active",

                    planType:
                  cleanText(
                      entitlementSnapshot
                          .planType,
                  ) ||
                  "paid",

                    billingCycle,

                    studentLimit,

                    deviceLimit,

                    features,

                    entitlementSnapshot,

                    startDate:
                  Timestamp.fromDate(
                      startDate,
                  ),

                    endDate:
                  Timestamp.fromDate(
                      endDate,
                  ),

                    assignedBy:
                  "google_play",

                    googlePlay:
                  subscriptionData
                      .googlePlay,

                    updatedAt:
                  FieldValue
                      .serverTimestamp(),
                  },
                  {
                    merge: true,
                  },
              );
              }
              /*
           * Idempotent history event.
           */
              if (lifecycleChange.changed) {
                transaction.set(
                  purchaseSnapshot.exists ? db.collection("subscription_history").doc(lifecycleChange.historyId) : historyRef,
                  {
                    ...subscriptionData,

                    subscriptionId:
                  subscriptionRef.id,

                    historyType:
                  purchaseSnapshot.exists ?
                    "google_play_lifecycle" :
                    "google_play_purchase",

                    lifecycleRevision: lifecycleChange.fields.lifecycleRevision,

                    createdAt:
                  FieldValue
                      .serverTimestamp(),
                  },
                  {
                    merge: true,
                  },
              );
              }
              /*
           * Global secure purchase-token index.
           *
           * Raw token is server-only and will
           * later be protected by Firestore Rules.
           */
              transaction.set(
                  purchaseRef,
                  {
                    ...lifecycleChange.fields,
                    ownerUid:
                  uid,

                    planId,

                    subscriptionId:
                  subscriptionRef.id,

                    productId,

                    basePlanId,

                    offerId,

                    billingCycle,

                    purchaseToken,

                    purchaseTokenHash:
                  purchaseHash,

                    linkedPurchaseTokenHash:
                  linkedHash,

                    subscriptionState,

                    acknowledgementState:
                  cleanText(
                      googlePurchase
                          .acknowledgementState,
                  ),

                    startDate:
                  Timestamp.fromDate(
                      startDate,
                  ),

                    endDate:
                  Timestamp.fromDate(
                      endDate,
                  ),

                    entitlementSnapshot,

                    lastOrderId:
                  latestOrderId,

                    testPurchase:
                  Boolean(
                      googlePurchase
                          .testPurchase,
                  ),

                    updatedAt:
                  FieldValue
                      .serverTimestamp(),

                    ...(
                  purchaseSnapshot.exists ?
                    {} :
                    {
                      createdAt:
                        FieldValue
                            .serverTimestamp(),
                    }
                    ),
                  },
                  {
                    merge: true,
                  },
              );


              /*
           * Mark old token as replaced for an
           * upgrade/downgrade/re-signup.
           */
              if (
                linkedPurchaseRef &&
            linkedSnapshot &&
            linkedSnapshot.exists
              ) {
                transaction.set(
                    linkedPurchaseRef,
                    {
                      replacedByTokenHash:
                    purchaseHash,

                      replacedAt:
                    FieldValue
                        .serverTimestamp(),

                      updatedAt:
                    FieldValue
                        .serverTimestamp(),
                    },
                    {
                      merge: true,
                    },
                );
              }


              /*
           * Payment record uses Google order
           * amount when Orders API returned it.
           */
              if (
                orderInfo &&
            orderInfo.orderId
              ) {
                const paymentHash =
              tokenHash(
                  orderInfo.orderId,
              );

                const paymentRef =
              db
                  .collection("payments")
                  .doc(
                      `play_${paymentHash.substring(0, 40)}`,
                  );

                let paymentStatus =
              cleanText(
                  orderInfo.state,
              ).toLowerCase();

                if (
                  orderInfo.state ===
              "PROCESSED"
                ) {
                  paymentStatus = "paid";
                } else if (
                  orderInfo.state ===
              "REFUNDED"
                ) {
                  paymentStatus = "refunded";
                }

                transaction.set(
                    paymentRef,
                    {
                      invoiceNo:
                    `PLAY-${orderInfo.orderId}`,

                      ownerUid:
                    uid,

                      subscriptionId:
                    subscriptionRef.id,

                      planId,

                      amount:
                    orderInfo.amount != null ?
                      orderInfo.amount :
                      0,

                      discount:
                    0,

                      finalAmount:
                    orderInfo.amount != null ?
                      orderInfo.amount :
                      0,

                      currencyCode:
                    orderInfo.currencyCode,

                      tax:
                    orderInfo.tax,

                      method:
                    "google_play",

                      transactionId:
                    orderInfo.orderId,

                      status:
                    paymentStatus ||
                    "verified",

                      paidAt:
                    orderInfo.createTime ?
                      Timestamp.fromDate(
                          orderInfo.createTime,
                      ) :
                      FieldValue
                          .serverTimestamp(),

                      addedBy:
                    "google_play",

                      googlePlay: {
                        productId,
                        basePlanId,
                        offerId,
                        purchaseTokenHash:
                      purchaseHash,
                        orderState:
                      orderInfo.state,
                        regionCode:
                      orderInfo.regionCode,
                      },

                      createdAt:
                    FieldValue
                        .serverTimestamp(),

                      updatedAt:
                    FieldValue
                        .serverTimestamp(),
                    },
                    {
                      merge: true,
                    },
                );
              }


              transactionResult = {
                subscriptionId:
              subscriptionRef.id,

                planId,

                planName:
              subscriptionData.planName,

                billingCycle,

                productId,

                basePlanId,

                offerId,

                startDate:
              startDate.toISOString(),

                endDate:
              endDate.toISOString(),

                subscriptionState,

                autoRenew:
              isAutoRenewing,

                purchaseTokenHash:
              purchaseHash,

                orderId:
              latestOrderId,

                testPurchase:
              Boolean(
                  googlePurchase
                      .testPurchase,
              ),
              };
            },
        );


        /*
     * Google recommends acknowledgement after
     * entitlement has been safely granted.
     */
        await acknowledgeIfRequired({
          purchaseToken,
          productId,
          acknowledgementState:
        cleanText(
            googlePurchase
                .acknowledgementState,
        ),
        });


        await purchaseRef.set(
            {
              acknowledgementState:
            "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED",

              acknowledgedAt:
            FieldValue.serverTimestamp(),

              updatedAt:
            FieldValue.serverTimestamp(),
            },
            {
              merge: true,
            },
        );


        return {
          ok: true,
          ...transactionResult,
        };
        } finally {
          try {
            await releaseFence(db, fence);
          } catch (_) {
            // Bounded lease expires even if cleanup fails. Never log raw API errors/tokens.
            console.warn("Google Play reconciliation lease cleanup failed.");
          }
        }
        /* eslint-enable indent */
      });


module.exports = {
  verifyGooglePlaySubscription,
};
