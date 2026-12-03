/* eslint-disable require-jsdoc, max-len */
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

const DEFAULT_LIBRARY_ID = "default_library";
function requireAuth(request) {
  const uid =
    request.auth &&
    request.auth.uid;

  if (!uid) {
    throw new HttpsError(
        "unauthenticated",
        "Please log in to continue.",
    );
  }

  return uid;
}
function cleanText(value) {
  return typeof value === "string" ? value.trim() : "";
}


function readPlanLimit(
    snapshot,
    canonicalKey,
    legacyKey,
) {
  const limits =
    snapshot &&
    typeof snapshot.limits === "object" ?
      snapshot.limits :
      null;

  const canonical =
    limits ?
      limits[canonicalKey] :
      null;

  if (
    canonical &&
    typeof canonical === "object"
  ) {
    const unlimited =
      canonical.unlimited === true;

    const value =
      Number.isInteger(canonical.value) ?
        canonical.value :
        -1;

    if (unlimited) {
      return {
        unlimited: true,
        value: 0,
      };
    }

    if (value > 0) {
      return {
        unlimited: false,
        value,
      };
    }

    throw new HttpsError(
        "failed-precondition",
        `Invalid purchased entitlement limit: ${canonicalKey}.`,
    );
  }

  const legacyValue =
    snapshot &&
    snapshot[legacyKey];

  if (Number.isInteger(legacyValue)) {
    if (legacyValue <= 0) {
      return {
        unlimited: true,
        value: 0,
      };
    }

    return {
      unlimited: false,
      value: legacyValue,
    };
  }

  throw new HttpsError(
      "failed-precondition",
      `Purchased entitlement is missing ${canonicalKey}.`,
  );
}


function getExpenseEntitlement(subscriptionData) {
  const snapshot =
    subscriptionData &&
    subscriptionData.entitlementSnapshot;

  if (
    !snapshot ||
    typeof snapshot !== "object"
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Purchased entitlement snapshot is missing. Please contact support.",
    );
  }

  return {
    expenseEntriesPerMonth: readPlanLimit(
        snapshot,
        "expenseEntriesPerMonth",
        "maxExpenseEntriesPerMonth",
    ),
  };
}


function ensureActiveSubscription(subscriptionData) {
  const rawStatus =
    subscriptionData &&
    subscriptionData.status;

  const status =
    cleanText(rawStatus).toLowerCase();

  if (
    status !== "active" &&
    status !== "trial"
  ) {
    throw new HttpsError(
        "permission-denied",
        "Your subscription is not active.",
    );
  }

  const endDate =
    subscriptionData &&
    subscriptionData.endDate;

  if (
    !(endDate instanceof Timestamp) ||
    endDate.toMillis() <= Date.now()
  ) {
    throw new HttpsError(
        "permission-denied",
        "Your subscription has expired.",
    );
  }
}
function daysInUtcMonth(year, monthIndex) {
  return new Date(
      Date.UTC(year, monthIndex + 1, 0),
  ).getUTCDate();
}


function addUtcMonthsClamped(anchorDate, monthsToAdd) {
  const targetMonthIndex =
    anchorDate.getUTCMonth() + monthsToAdd;

  const targetYear =
    anchorDate.getUTCFullYear() +
    Math.floor(targetMonthIndex / 12);

  const normalizedMonth =
    ((targetMonthIndex % 12) + 12) % 12;

  const targetDay = Math.min(
      anchorDate.getUTCDate(),
      daysInUtcMonth(
          targetYear,
          normalizedMonth,
      ),
  );

  return new Date(Date.UTC(
      targetYear,
      normalizedMonth,
      targetDay,
      anchorDate.getUTCHours(),
      anchorDate.getUTCMinutes(),
      anchorDate.getUTCSeconds(),
      anchorDate.getUTCMilliseconds(),
  ));
}


function getExpenseBillingPeriod(
    subscriptionData,
    nowMillis = Date.now(),
) {
  const snapshot =
    subscriptionData &&
    subscriptionData.entitlementSnapshot;

  const snapshotStartDate =
    snapshot &&
    snapshot.startDate;

  const subscriptionStartDate =
    subscriptionData &&
    subscriptionData.startDate;

  const rawStartDate =
    snapshotStartDate instanceof Timestamp ?
      snapshotStartDate :
      subscriptionStartDate;

  if (!(rawStartDate instanceof Timestamp)) {
    throw new HttpsError(
        "failed-precondition",
        "Subscription start date is missing.",
    );
  }

  const startDate =
    rawStartDate.toDate();

  const now =
    new Date(nowMillis);

  if (
    !Number.isFinite(now.getTime()) ||
    now.getTime() < startDate.getTime()
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Subscription billing period is not active yet.",
    );
  }

  let monthOffset =
    (now.getUTCFullYear() -
      startDate.getUTCFullYear()) *
      12 +
    (now.getUTCMonth() -
      startDate.getUTCMonth());

  if (monthOffset < 0) {
    monthOffset = 0;
  }

  let periodStart =
    addUtcMonthsClamped(
        startDate,
        monthOffset,
    );

  if (periodStart.getTime() > now.getTime()) {
    monthOffset -= 1;

    periodStart =
      addUtcMonthsClamped(
          startDate,
          monthOffset,
      );
  }

  const naturalPeriodEnd =
    addUtcMonthsClamped(
        startDate,
        monthOffset + 1,
    );

  const subscriptionEndDate =
    subscriptionData &&
    subscriptionData.endDate;

  let periodEnd =
    naturalPeriodEnd;

  if (
    subscriptionEndDate instanceof Timestamp &&
    subscriptionEndDate.toMillis() <
      naturalPeriodEnd.getTime()
  ) {
    periodEnd =
      subscriptionEndDate.toDate();
  }

  if (periodEnd.getTime() <= periodStart.getTime()) {
    throw new HttpsError(
        "failed-precondition",
        "Invalid subscription billing period.",
    );
  }

  return {
    periodIndex: monthOffset,
    periodKey: String(periodStart.getTime()),
    startMillis: periodStart.getTime(),
    endMillis: periodEnd.getTime(),
  };
}

function getExpenseUsageCounterPath(
    uid,
    libraryId,
    periodKey,
) {
  const cleanUid = cleanText(uid);
  const cleanLibraryId = cleanText(libraryId);
  const cleanPeriodKey = cleanText(periodKey);

  if (
    !cleanUid ||
    !cleanLibraryId ||
    !cleanPeriodKey
  ) {
    throw new HttpsError(
        "invalid-argument",
        "Expense usage counter identity is invalid.",
    );
  }

  return [
    "users",
    cleanUid,
    "libraries",
    cleanLibraryId,
    "entitlement_internal",
    "expense_monthly_usage",
    "periods",
    cleanPeriodKey,
  ].join("/");
}


function normalizeExpenseUsage(value) {
  if (
    Number.isInteger(value) &&
    value >= 0
  ) {
    return value;
  }

  return 0;
}


function ensureExpenseLimitAllows(
    limit,
    currentUsage,
) {
  if (
    !limit ||
    typeof limit !== "object"
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Expense entitlement is invalid.",
    );
  }

  if (limit.unlimited === true) {
    return;
  }

  const maxAllowed = limit.value;

  if (
    !Number.isInteger(maxAllowed) ||
    maxAllowed <= 0
  ) {
    throw new HttpsError(
        "failed-precondition",
        "Expense entitlement limit is invalid.",
    );
  }

  const used =
    normalizeExpenseUsage(currentUsage);

  if (used >= maxAllowed) {
    throw new HttpsError(
        "resource-exhausted",
        `Expense limit reached. Your current plan allows up to ` +
          `${maxAllowed} expenses in this billing month.`,
        {
          reason: "expense-limit",
          limit: maxAllowed,
          current: used,
          requested: 1,
          remaining: 0,
        },
    );
  }
}
async function readExistingExpenseUsage(
    transaction,
    expensesRef,
    deletedRecordsRef,
    period,
) {
  const periodStart =
    Timestamp.fromMillis(
        period.startMillis,
    );

  const periodEnd =
    Timestamp.fromMillis(
        period.endMillis,
    );

  const activeQuery =
    expensesRef
        .where(
            "createdAt",
            ">=",
            periodStart,
        )
        .where(
            "createdAt",
            "<",
            periodEnd,
        );

  const deletedQuery =
    deletedRecordsRef
        .where(
            "createdAt",
            ">=",
            periodStart,
        )
        .where(
            "createdAt",
            "<",
            periodEnd,
        );

  const activeSnapshot =
    await transaction.get(activeQuery);

  const deletedSnapshot =
    await transaction.get(deletedQuery);

  let deletedExpenseCount = 0;

  for (const document of deletedSnapshot.docs) {
    const data =
      document.data() || {};

    if (
      cleanText(data.module).toLowerCase() ===
      "expenses"
    ) {
      deletedExpenseCount += 1;
    }
  }

  return (
    activeSnapshot.size +
    deletedExpenseCount
  );
}


function validateExpenseInput(data) {
  const expenseId =
    cleanText(
        data && data.expenseId,
    );

  const title =
    cleanText(
        data && data.title,
    );

  const amount =
    Number(
        data && data.amount,
    );

  if (
    !expenseId ||
    expenseId.includes("/")
  ) {
    throw new HttpsError(
        "invalid-argument",
        "Invalid expense submission ID.",
    );
  }

  if (!title) {
    throw new HttpsError(
        "invalid-argument",
        "Expense title is required.",
    );
  }

  if (
    !Number.isFinite(amount) ||
    amount <= 0
  ) {
    throw new HttpsError(
        "invalid-argument",
        "Please enter a valid expense amount.",
    );
  }

  return {
    expenseId,
    title,
    amount,
  };
}


function expenseIdentityMatches(
    existingData,
    uid,
    libraryId,
    title,
    amount,
) {
  const rawExistingAmount =
    existingData &&
    existingData.amount;

  const existingAmount =
    typeof rawExistingAmount === "number" ?
      rawExistingAmount :
      Number(rawExistingAmount);

  return (
    existingData &&
    existingData.ownerUid === uid &&
    existingData.libraryId === libraryId &&
    cleanText(existingData.title)
        .toLowerCase() ===
      cleanText(title).toLowerCase() &&
    Number.isFinite(existingAmount) &&
    existingAmount === amount
  );
}


const createExpenseWithLimit =
  onCall(async (request) => {
    const uid =
      requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const {
      expenseId,
      title,
      amount,
    } = validateExpenseInput(
        request.data,
    );

    const libraryId =
      DEFAULT_LIBRARY_ID;

    const ownerRef =
      db
          .collection("users")
          .doc(uid);

    const libraryRef =
      ownerRef
          .collection("libraries")
          .doc(libraryId);

    const subscriptionRef =
      ownerRef
          .collection("subscription")
          .doc("current");

    const expensesRef =
      libraryRef
          .collection("expenses");

    const deletedRecordsRef =
      libraryRef
          .collection("deleted_records");

    const expenseRef =
      expensesRef.doc(expenseId);

    const dashboardStatsRef =
      libraryRef
          .collection("dashboard_stats")
          .doc("current");

    const result =
      await db.runTransaction(
          async (transaction) => {
            await assertOwnerNotBlocked(db, uid, transaction);
            /*
             * Idempotency first:
             *
             * Agar same request pehle commit ho chuki thi,
             * retry quota ko dobara consume nahi karega.
             */
            const existingExpense =
              await transaction.get(
                  expenseRef,
              );

            if (existingExpense.exists) {
              const existingData =
                existingExpense.data() || {};

              if (
                !expenseIdentityMatches(
                    existingData,
                    uid,
                    libraryId,
                    title,
                    amount,
                )
              ) {
                throw new HttpsError(
                    "already-exists",
                    "Expense submission ID is already used for different data.",
                );
              }

              return {
                outcome:
                  "alreadyCommitted",
                expenseId,
              };
            }

            const subscriptionSnapshot =
              await transaction.get(
                  subscriptionRef,
              );

            if (
              !subscriptionSnapshot.exists
            ) {
              throw new HttpsError(
                  "failed-precondition",
                  "Active subscription not found.",
              );
            }

            const subscriptionData =
              subscriptionSnapshot.data() ||
              {};

            ensureActiveSubscription(
                subscriptionData,
            );

            const entitlement =
              getExpenseEntitlement(
                  subscriptionData,
              );

            const period =
              getExpenseBillingPeriod(
                  subscriptionData,
                  Date.now(),
              );

            const counterPath =
              getExpenseUsageCounterPath(
                  uid,
                  libraryId,
                  period.periodKey,
              );

            const counterRef =
              db.doc(counterPath);

            const counterSnapshot =
              await transaction.get(
                  counterRef,
              );

            let currentUsage;

            if (counterSnapshot.exists) {
              currentUsage =
                normalizeExpenseUsage(
                    counterSnapshot
                        .data()
                        .createdCount,
                );
            } else {
              /*
               * First use after enabling Expense Limit:
               *
               * Current billing period ke existing expense
               * records bhi count honge.
               *
               * Deleted expense bhi count hoga so delete
               * karke quota bypass nahi ho sakta.
               */
              currentUsage =
                await readExistingExpenseUsage(
                    transaction,
                    expensesRef,
                    deletedRecordsRef,
                    period,
                );
            }

            ensureExpenseLimitAllows(
                entitlement
                    .expenseEntriesPerMonth,
                currentUsage,
            );

            const usageAfter =
              currentUsage + 1;

            const limit =
              entitlement
                  .expenseEntriesPerMonth;

            const remainingAfter =
              limit.unlimited ?
                null :
                Math.max(
                    0,
                    limit.value -
                      usageAfter,
                );

            transaction.set(
                expenseRef,
                {
                  id: expenseId,
                  title,
                  amount,
                  createdAt:
                    FieldValue
                        .serverTimestamp(),
                  ownerUid: uid,
                  libraryId,
                },
            );

            transaction.set(
                dashboardStatsRef,
                {

                  expenses:
                      FieldValue.increment(
                          amount,
                      ),

                  earning:
                      FieldValue.increment(
                          -amount,
                      ),

                  expenseEntriesUsed:
                      usageAfter,

                  expenseUsagePeriodStart:
                      Timestamp.fromMillis(
                          period.startMillis,
                      ),

                  expenseUsagePeriodEnd:
                      Timestamp.fromMillis(
                          period.endMillis,
                      ),

                  updatedAt:
                      FieldValue.serverTimestamp(),
                },
                {
                  merge: true,
                },
            );

            transaction.set(
                counterRef,
                {
                  ownerUid: uid,
                  libraryId,
                  periodKey:
                    period.periodKey,
                  periodIndex:
                    period.periodIndex,
                  periodStart:
                    Timestamp.fromMillis(
                        period.startMillis,
                    ),
                  periodEnd:
                    Timestamp.fromMillis(
                        period.endMillis,
                    ),
                  createdCount:
                    usageAfter,
                  updatedAt:
                    FieldValue
                        .serverTimestamp(),
                  ifInitializedFromExisting:
                    !counterSnapshot.exists,
                  ...(!counterSnapshot.exists ?
                    {
                      createdAt:
                        FieldValue
                            .serverTimestamp(),
                    } :
                    {}),
                },
                {
                  merge: true,
                },
            );

            return {
              outcome: "created",
              expenseId,
              usageAfter,
              remaining:
                remainingAfter,
              unlimited:
                limit.unlimited,
              limit:
                limit.unlimited ?
                  null :
                  limit.value,
              periodStartMillis:
                period.startMillis,
              periodEndMillis:
                period.endMillis,
            };
          },
      );

    return result;
  });
module.exports = {
  getExpenseEntitlement,
  ensureActiveSubscription,
  getExpenseBillingPeriod,
  getExpenseUsageCounterPath,
  normalizeExpenseUsage,
  ensureExpenseLimitAllows,
  createExpenseWithLimit,
};
