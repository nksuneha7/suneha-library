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
  getFirestore,
} = require("firebase-admin/firestore");
const {getAndroidPublisher} = require("./play_android_publisher");

if (getApps().length === 0) {
  initializeApp();
}

const db = getFirestore();

const PACKAGE_NAME = "com.sunehalibrary.app";

function cleanText(value) {
  return value == null ? "" : String(value).trim();
}

function safeMap(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return {};
  }
  return value;
}

function validProductId(value) {
  return /^[a-z0-9][a-z0-9_.]{0,39}$/.test(value);
}

function validBasePlanId(value) {
  return /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(value);
}

function moneyInr(value) {
  const amount = Number(value);

  if (!Number.isFinite(amount) || amount <= 0) {
    throw new HttpsError(
        "failed-precondition",
        "Enabled Google Play billing periods must have a price greater than 0.",
    );
  }

  const rounded = Math.round(amount * 100) / 100;
  const units = Math.floor(rounded);
  const nanos = Math.round((rounded - units) * 1000000000);

  return {
    currencyCode: "INR",
    units: String(units),
    nanos,
  };
}

async function requireSuperAdmin(request) {
  const uid = request && request.auth && request.auth.uid;

  if (!uid) {
    throw new HttpsError(
        "unauthenticated",
        "Super Admin authentication required.",
    );
  }

  const snapshot = await db
      .collection("super_admins")
      .doc(uid)
      .get();

  const data = snapshot.data() || {};

  if (
    !snapshot.exists ||
    data.role !== "super_admin" ||
    data.isActive !== true
  ) {
    throw new HttpsError(
        "permission-denied",
        "Only an active Super Admin can manage Google Play Billing.",
    );
  }

  return uid;
}

function readBasePlanSpecs(planData) {
  const play = safeMap(planData.playBilling);
  const prices = safeMap(planData.prices);

  const specs = [
    {
      cycle: "monthly",
      enabled: play.monthlyEnabled === true,
      id: cleanText(play.monthlyBasePlanId),
      duration: "P1M",
      price: Number(prices.monthly || 0),
    },
    {
      cycle: "sixMonths",
      enabled: play.sixMonthEnabled === true,
      id: cleanText(play.sixMonthBasePlanId),
      duration: "P6M",
      price: Number(prices.sixMonth || 0),
    },
    {
      cycle: "yearly",
      enabled: play.yearlyEnabled === true,
      id: cleanText(play.yearlyBasePlanId),
      duration: "P1Y",
      price: Number(prices.yearly || 0),
    },
  ];

  for (const spec of specs) {
    if (!spec.enabled) {
      continue;
    }

    if (!spec.id || !validBasePlanId(spec.id)) {
      throw new HttpsError(
          "failed-precondition",
          `${spec.cycle} Base Plan ID is missing or invalid.`,
      );
    }

    moneyInr(spec.price);
  }

  return specs.filter((spec) => spec.enabled);
}

async function getRegionsVersion(seedPrice) {
  try {
    const response = await getAndroidPublisher()
        .monetization
        .convertRegionPrices({
          packageName: PACKAGE_NAME,
          requestBody: {
            price: moneyInr(seedPrice),
          },
        });

    const version = cleanText(
        response.data &&
        response.data.regionVersion &&
        response.data.regionVersion.version,
    );

    if (!version) {
      throw new Error("Google Play regions version missing.");
    }

    return version;
  } catch (error) {
    throwPlayError(
        error,
        "Could not load Google Play pricing regions.",
    );
  }
}

async function getSubscription(productId) {
  try {
    const response = await getAndroidPublisher()
        .monetization
        .subscriptions
        .get({
          packageName: PACKAGE_NAME,
          productId,
        });

    return response.data || {};
  } catch (error) {
    const status = error && error.response && error.response.status;

    if (status === 404) {
      return null;
    }

    throwPlayError(
        error,
        "Could not read Google Play subscription.",
    );
  }
}

function buildBasePlan(spec) {
  return {
    basePlanId: spec.id,
    autoRenewingBasePlanType: {
      billingPeriodDuration: spec.duration,
    },
    regionalConfigs: [
      {
        regionCode: "IN",
        newSubscriberAvailability: true,
        price: moneyInr(spec.price),
      },
    ],
  };
}

function buildListing(planData) {
  const name = cleanText(planData.name) || "Suneha Library";
  const rawDescription = cleanText(planData.description) ||
    `${name} subscription for Suneha Library.`;

  return {
    languageCode: "en-US",
    title: name,
    description: rawDescription.substring(0, 200),
    benefits: [],
  };
}

async function createSubscription({
  productId,
  planData,
  specs,
  regionsVersion,
}) {
  const params = {
    packageName: PACKAGE_NAME,
    productId,
    requestBody: {
      packageName: PACKAGE_NAME,
      productId,
      basePlans: specs.map(buildBasePlan),
      listings: [buildListing(planData)],
    },
  };

  params["regionsVersion.version"] = regionsVersion;

  try {
    const response = await getAndroidPublisher()
        .monetization
        .subscriptions
        .create(params);

    return response.data || {};
  } catch (error) {
    throwPlayError(
        error,
        "Could not create Google Play subscription.",
    );
  }
}

async function syncConfiguredBasePlanStates({
  productId,
  planData,
  specs,
}) {
  let subscription = await getSubscription(productId);

  if (!subscription) {
    throw new HttpsError(
        "not-found",
        "Google Play subscription was not found after sync.",
    );
  }

  const play = safeMap(planData.playBilling);
  const previousSync = safeMap(planData.playCatalogSync);
  const previousBasePlans = Array.isArray(previousSync.basePlans) ?
    previousSync.basePlans :
    [];

  const managedIds = new Set([
    cleanText(play.monthlyBasePlanId),
    cleanText(play.sixMonthBasePlanId),
    cleanText(play.yearlyBasePlanId),
    ...previousBasePlans.map(
        (item) => cleanText(item && item.basePlanId),
    ),
  ].filter((value) => value));

  const enabledIds = new Set(specs.map((spec) => spec.id));
  const results = [];

  for (const basePlan of subscription.basePlans || []) {
    const basePlanId = cleanText(basePlan && basePlan.basePlanId);

    if (!basePlanId || !managedIds.has(basePlanId)) {
      continue;
    }

    const shouldBeActive = enabledIds.has(basePlanId);
    const state = cleanText(basePlan && basePlan.state);

    if (shouldBeActive && state !== "ACTIVE") {
      try {
        await getAndroidPublisher()
            .monetization
            .subscriptions
            .basePlans
            .activate({
              packageName: PACKAGE_NAME,
              productId,
              basePlanId,
              requestBody: {},
            });
      } catch (error) {
        throwPlayError(
            error,
            `Could not activate Base Plan "${basePlanId}".`,
        );
      }
    }

    if (!shouldBeActive && state === "ACTIVE") {
      try {
        await getAndroidPublisher()
            .monetization
            .subscriptions
            .basePlans
            .deactivate({
              packageName: PACKAGE_NAME,
              productId,
              basePlanId,
              requestBody: {},
            });
      } catch (error) {
        throwPlayError(
            error,
            `Could not deactivate Base Plan "${basePlanId}".`,
        );
      }
    }
  }

  subscription = await getSubscription(productId);

  for (const spec of specs) {
    const basePlan = Array.isArray(subscription && subscription.basePlans) ?
      subscription.basePlans.find(
          (item) => cleanText(item && item.basePlanId) === spec.id,
      ) :
      null;

    if (!basePlan) {
      throw new HttpsError(
          "failed-precondition",
          `Google Play Base Plan "${spec.id}" is missing after sync.`,
      );
    }

    results.push({
      billingCycle: spec.cycle,
      basePlanId: spec.id,
      active: cleanText(basePlan.state) === "ACTIVE",
    });
  }

  return results;
}

function existingDuration(basePlan) {
  const autoRenewing = safeMap(
      basePlan && basePlan.autoRenewingBasePlanType,
  );
  return cleanText(autoRenewing.billingPeriodDuration);
}

function assertBasePlanCompatible(basePlan, spec) {
  const duration = existingDuration(basePlan);

  if (duration && duration !== spec.duration) {
    throw new HttpsError(
        "failed-precondition",
        `Base Plan "${spec.id}" already exists with billing period ${duration}. ` +
          `Its duration cannot be changed to ${spec.duration}. Use a new Base Plan ID.`,
        {
          reason: "immutable-base-plan-duration",
          basePlanId: spec.id,
          existingDuration: duration,
          requestedDuration: spec.duration,
        },
    );
  }
}

function regionalConfigsForUpdate(basePlan, spec) {
  const existingConfigs = Array.isArray(
      basePlan && basePlan.regionalConfigs,
  ) ? basePlan.regionalConfigs : [];

  const retained = existingConfigs
      .filter((item) => cleanText(item && item.regionCode) !== "IN")
      .map((item) => ({...item}));

  retained.push({
    regionCode: "IN",
    newSubscriberAvailability: true,
    price: moneyInr(spec.price),
  });

  return retained;
}

function sanitizeExistingBasePlan(basePlan) {
  const value = {...safeMap(basePlan)};
  delete value.state;
  return value;
}

function mergeBasePlans(subscription, specs) {
  const existing = Array.isArray(subscription.basePlans) ?
    subscription.basePlans :
    [];

  const specById = new Map(
      specs.map((spec) => [spec.id, spec]),
  );

  const merged = existing.map((basePlan) => {
    const basePlanId = cleanText(basePlan && basePlan.basePlanId);
    const spec = specById.get(basePlanId);

    if (!spec) {
      return sanitizeExistingBasePlan(basePlan);
    }

    assertBasePlanCompatible(basePlan, spec);

    const cleaned = sanitizeExistingBasePlan(basePlan);
    const existingType = safeMap(
        cleaned.autoRenewingBasePlanType,
    );

    return {
      ...cleaned,
      basePlanId: spec.id,
      autoRenewingBasePlanType: {
        ...existingType,
        billingPeriodDuration: spec.duration,
      },
      regionalConfigs: regionalConfigsForUpdate(
          basePlan,
          spec,
      ),
    };
  });

  const existingIds = new Set(
      existing.map((item) => cleanText(item && item.basePlanId)),
  );

  for (const spec of specs) {
    if (!existingIds.has(spec.id)) {
      merged.push(buildBasePlan(spec));
    }
  }

  return merged;
}

function mergeListings(subscription, planData) {
  const existing = Array.isArray(subscription.listings) ?
    subscription.listings :
    [];

  const desired = buildListing(planData);
  const retained = existing
      .filter(
          (item) => cleanText(item && item.languageCode) !== "en-US",
      )
      .map((item) => ({...item}));

  retained.push(desired);
  return retained;
}

async function updateSubscription({
  productId,
  planData,
  specs,
  subscription,
  regionsVersion,
}) {
  try {
    const response = await getAndroidPublisher()
        .monetization
        .subscriptions
        .patch({
          "packageName": PACKAGE_NAME,
          productId,
          "updateMask": "basePlans,listings",
          "regionsVersion.version": regionsVersion,
          "requestBody": {
            packageName: PACKAGE_NAME,
            productId,
            basePlans: mergeBasePlans(subscription, specs),
            listings: mergeListings(subscription, planData),
          },
        });

    return response.data || {};
  } catch (error) {
    throwPlayError(
        error,
        "Could not update Google Play subscription.",
    );
  }
}

function throwPlayError(error, fallbackMessage) {
  if (error instanceof HttpsError) {
    throw error;
  }

  const status = error && error.response && error.response.status;
  const googleMessage = cleanText(
      error &&
      error.response &&
      error.response.data &&
      error.response.data.error &&
      error.response.data.error.message,
  );

  console.error(
      "Google Play catalog error:",
      {
        stage: fallbackMessage,
        status,
        googleMessage: googleMessage || "",
        rawMessage: cleanText(error && error.message),
        packageName: PACKAGE_NAME,
      },
  );

  if (status === 400) {
    throw new HttpsError(
        "failed-precondition",
        googleMessage || fallbackMessage,
    );
  }

  if (status === 403) {
    const stage =
     cleanText(fallbackMessage) ||
     "Google Play catalog operation failed.";

    throw new HttpsError(
        "failed-precondition",
        `${stage} Google Play API returned 403: ` +
         `${googleMessage || "The caller does not have permission."}`,
        {
          reason: "play-api-permission",
          stage,
          status: 403,
          googleMessage:
           googleMessage ||
           "The caller does not have permission.",
        },
    );
  }

  if (status === 409) {
    throw new HttpsError(
        "aborted",
        "Google Play catalog changed at the same time. Please retry.",
    );
  }

  throw new HttpsError(
      "unavailable",
      googleMessage || fallbackMessage,
  );
}

async function deactivateManagedBasePlans(
    productId,
    planData,
) {
  if (!productId) {
    return [];
  }

  const play = safeMap(planData.playBilling);
  const previousSync = safeMap(planData.playCatalogSync);

  const previousBasePlans =
    Array.isArray(previousSync.basePlans) ?
      previousSync.basePlans :
      [];

  const managedIds = new Set([
    cleanText(play.monthlyBasePlanId),
    cleanText(play.sixMonthBasePlanId),
    cleanText(play.yearlyBasePlanId),
    ...previousBasePlans.map(
        (item) => cleanText(item && item.basePlanId),
    ),
  ].filter((value) => value));

  if (managedIds.size === 0) {
    return [];
  }

  const subscription = await getSubscription(productId);

  if (!subscription) {
    return [];
  }

  const results = [];

  for (const basePlan of subscription.basePlans || []) {
    const basePlanId =
      cleanText(basePlan && basePlan.basePlanId);

    if (!basePlanId || !managedIds.has(basePlanId)) {
      continue;
    }

    const state = cleanText(basePlan && basePlan.state);

    if (state === "ACTIVE") {
      try {
        await getAndroidPublisher()
            .monetization
            .subscriptions
            .basePlans
            .deactivate({
              packageName: PACKAGE_NAME,
              productId,
              basePlanId,
              requestBody: {},
            });
      } catch (error) {
        throwPlayError(
            error,
            `Could not deactivate Base Plan "${basePlanId}".`,
        );
      }
    }

    results.push({
      basePlanId,
      active: false,
    });
  }

  return results;
}


async function writeFailure(planRef, error) {
  const message = cleanText(error && error.message) ||
    "Google Play catalog creation failed.";

  await planRef.set({
    playCatalogSync: {
      status: "failed",
      lastAttemptAt: FieldValue.serverTimestamp(),
      lastError: message.substring(0, 300),
    },
  }, {merge: true});
}

const createGooglePlayPlanCatalog = onCall(
    {
      serviceAccount:
        "suneha-play-billing@my123-99994.iam.gserviceaccount.com",
    },
    async (request) => {
      const adminUid = await requireSuperAdmin(request);
      const planId = cleanText(request.data && request.data.planId);

      if (!planId) {
        throw new HttpsError(
            "invalid-argument",
            "Plan ID is required.",
        );
      }

      const planRef = db.collection("plans").doc(planId);
      const planSnapshot = await planRef.get();

      if (!planSnapshot.exists) {
        throw new HttpsError(
            "not-found",
            "Suneha plan not found.",
        );
      }

      const planData = planSnapshot.data() || {};
      const play = safeMap(planData.playBilling);
      const previousSync = safeMap(planData.playCatalogSync);

      const productId = cleanText(play.productId);
      const previousProductId =
   cleanText(previousSync.productId);

      try {
        if (
          planData.isFirstFreePlan === true ||
      planData.planType === "trial"
        ) {
          throw new HttpsError(
              "failed-precondition",
              "Trial plans cannot be created in Google Play Billing.",
          );
        }

        if (play.enabled !== true) {
          const productToDisable =
       previousProductId || productId;

          const basePlans =
       await deactivateManagedBasePlans(
           productToDisable,
           planData,
       );

          await planRef.set({
            playCatalogSync: {
              status: "disabled",
              packageName: PACKAGE_NAME,
              productId: productToDisable,
              basePlans,
              lastError: "",
              lastAttemptAt: FieldValue.serverTimestamp(),
              lastSuccessAt: FieldValue.serverTimestamp(),
              syncedBy: adminUid,
            },
          }, {merge: true});

          await db.collection("admin_logs").add({
            adminUid,
            action: "disable_google_play_plan",
            targetType: "plan",
            targetId: planId,
            newValue: {
              productId: productToDisable,
              basePlans,
            },
            createdAt: FieldValue.serverTimestamp(),
          });

          return {
            ok: true,
            disabled: true,
            createdNow: false,
            planId,
            productId: productToDisable,
            basePlans,
          };
        }

        if (
          previousProductId &&
     previousProductId !== productId
        ) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play Product ID cannot be changed after the plan has been synced. Create a new plan for a new Product ID.",
              {
                reason: "immutable-product-id",
                existingProductId: previousProductId,
                requestedProductId: productId,
              },
          );
        }

        if (!validProductId(productId)) {
          throw new HttpsError(
              "failed-precondition",
              "Google Play Product ID is missing or invalid.",
          );
        }

        const specs = readBasePlanSpecs(planData);

        if (specs.length === 0) {
          throw new HttpsError(
              "failed-precondition",
              "Enable at least one Google Play billing period.",
          );
        }

        let subscription = await getSubscription(productId);
        let createdNow = false;
        const regionsVersion = await getRegionsVersion(specs[0].price);

        if (!subscription) {
          subscription = await createSubscription({
            productId,
            planData,
            specs,
            regionsVersion,
          });

          createdNow = true;
        } else {
          subscription = await updateSubscription({
            productId,
            planData,
            specs,
            subscription,
            regionsVersion,
          });
        }

        const basePlans = await syncConfiguredBasePlanStates({
          productId,
          planData,
          specs,
        });

        await planRef.set({
          playCatalogSync: {
            status: "synced",
            packageName: PACKAGE_NAME,
            productId,
            region: "IN",
            currency: "INR",
            createdNow,
            basePlans,
            lastError: "",
            lastAttemptAt: FieldValue.serverTimestamp(),
            lastSuccessAt: FieldValue.serverTimestamp(),
            syncedBy: adminUid,
          },
        }, {merge: true});

        await db.collection("admin_logs").add({
          adminUid,
          action: createdNow ?
        "create_google_play_plan" :
        "update_google_play_plan",
          targetType: "plan",
          targetId: planId,
          newValue: {
            productId,
            basePlans,
          },
          createdAt: FieldValue.serverTimestamp(),
        });

        return {
          ok: true,
          createdNow,
          planId,
          productId,
          basePlans,
        };
      } catch (error) {
        try {
          await writeFailure(planRef, error);
        } catch (writeError) {
          console.error(
              "Could not save Google Play failure status:",
              writeError && writeError.message,
          );
        }
        throw error;
      }
    },
);

module.exports = {
  createGooglePlayPlanCatalog,
};
