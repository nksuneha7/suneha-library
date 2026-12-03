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


function cleanText(value, maxLength = 120) {
  const text =
    typeof value === "string" ?
      value.trim() :
      "";

  return text.length > maxLength ?
    text.substring(0, maxLength) :
    text;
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


function getDeviceEntitlement(subscriptionData) {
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

  const legacyKey =
    Number.isInteger(snapshot.maxDevices) ?
      "maxDevices" :
      "deviceLimit";

  return {
    devices: readPlanLimit(
        snapshot,
        "devices",
        legacyKey,
    ),
  };
}


function ensureActiveSubscription(subscriptionData) {
  const status =
    cleanText(
        subscriptionData &&
        subscriptionData.status,
        32,
    ).toLowerCase();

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


function validDeviceId(value) {
  return (
    typeof value === "string" &&
    value.length >= 16 &&
    value.length <= 128 &&
    /^[A-Za-z0-9_-]+$/.test(value)
  );
}


const registerOwnerDevice =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const rawDeviceId =
      request.data &&
      request.data.deviceId;

    const deviceId =
      typeof rawDeviceId === "string" ?
        rawDeviceId.trim() :
        "";

    if (!validDeviceId(deviceId)) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid device identifier.",
      );
    }

    const ownerRef =
      db.collection("users").doc(uid);

    const subscriptionRef =
      ownerRef
          .collection("subscription")
          .doc("current");

    const devicesRef =
      ownerRef.collection("devices");

    const deviceRef =
      devicesRef.doc(deviceId);

    const lockRef =
      ownerRef
          .collection("internal")
          .doc("device_registration_lock");

    return db.runTransaction(
        async (transaction) => {
          await assertOwnerNotBlocked(db, uid, transaction);
          const lockSnap =
            await transaction.get(
                lockRef,
            );

          const subscriptionSnap =
            await transaction.get(
                subscriptionRef,
            );

          const deviceSnap =
            await transaction.get(
                deviceRef,
            );

          const devicesCountSnapshot =
            await transaction.get(
                devicesRef.count(),
            );

          if (!subscriptionSnap.exists) {
            throw new HttpsError(
                "permission-denied",
                "Active subscription not found.",
            );
          }

          const subscriptionData =
            subscriptionSnap.data() || {};

          ensureActiveSubscription(
              subscriptionData,
          );

          const entitlement =
            getDeviceEntitlement(
                subscriptionData,
            );

          const countValue =
            devicesCountSnapshot
                .data()
                .count;

          const currentDevices =
            Number.isInteger(countValue) &&
            countValue >= 0 ?
              countValue :
              0;

          const alreadyRegistered =
            deviceSnap.exists;

          /*
           * Same registered device dobara login kare
           * to naya slot consume nahi hoga.
           *
           * Sirf NEW device par limit check hogi.
           */
          if (
            !alreadyRegistered &&
            !entitlement.devices.unlimited &&
            currentDevices >=
              entitlement.devices.value
          ) {
            throw new HttpsError(
                "resource-exhausted",
                `Device limit reached. Your plan allows maximum ${entitlement.devices.value} device(s).`,
                {
                  reason: "device-limit",
                  limit:
                    entitlement.devices.value,
                  current:
                    currentDevices,
                  requested: 1,
                  remaining: 0,
                },
            );
          }

          const oldLockData =
            lockSnap.data() || {};

          const oldLockVersion =
            Number.isInteger(
                oldLockData.version,
            ) ?
              oldLockData.version :
              0;

          /*
           * Common lock:
           * do new devices same time last slot
           * consume nahi kar sakte.
           */
          transaction.set(
              lockRef,
              {
                version:
                  oldLockVersion + 1,

                ownerUid: uid,

                updatedAt:
                  FieldValue.serverTimestamp(),
              },
              {
                merge: true,
              },
          );

          const deviceData = {
            id: deviceId,

            ownerUid: uid,

            deviceName:
              cleanText(
                  request.data &&
                  request.data.deviceName,
              ),

            manufacturer:
              cleanText(
                  request.data &&
                  request.data.manufacturer,
              ),

            model:
              cleanText(
                  request.data &&
                  request.data.model,
              ),

            platform:
              cleanText(
                  request.data &&
                  request.data.platform,
                  50,
              ),

            appVersion:
              cleanText(
                  request.data &&
                  request.data.appVersion,
                  50,
              ),

            buildNumber:
              cleanText(
                  request.data &&
                  request.data.buildNumber,
                  50,
              ),

            lastSeenAt:
              FieldValue.serverTimestamp(),
          };

          if (!alreadyRegistered) {
            deviceData.createdAt =
              FieldValue.serverTimestamp();
          }

          transaction.set(
              deviceRef,
              deviceData,
              {
                merge: true,
              },
          );

          const devicesAfter =
            alreadyRegistered ?
              currentDevices :
              currentDevices + 1;

          return {
            deviceId,

            alreadyRegistered,

            devicesAfter,

            unlimited:
              entitlement.devices.unlimited,

            limit:
              entitlement.devices.unlimited ?
                null :
                entitlement.devices.value,
          };
        },
    );
  });


const listOwnerDevices =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const snapshot = await db
        .collection("users")
        .doc(uid)
        .collection("devices")
        .get();

    const devices = snapshot.docs.map((document) => {
      const data = document.data() || {};
      const lastSeenAt = data.lastSeenAt;

      return {
        deviceId: document.id,
        deviceName: cleanText(data.deviceName),
        manufacturer: cleanText(data.manufacturer),
        model: cleanText(data.model),
        platform: cleanText(data.platform, 50),
        appVersion: cleanText(data.appVersion, 50),
        lastSeenAtMillis:
          lastSeenAt instanceof Timestamp ?
            lastSeenAt.toMillis() :
            null,
      };
    });

    devices.sort((left, right) =>
      (right.lastSeenAtMillis || 0) -
      (left.lastSeenAtMillis || 0));

    return {devices};
  });


const validateOwnerDevice =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const rawDeviceId =
      request.data &&
      request.data.deviceId;

    const deviceId =
      typeof rawDeviceId === "string" ?
        rawDeviceId.trim() :
        "";

    if (!validDeviceId(deviceId)) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid device identifier.",
      );
    }

    const deviceSnapshot = await db
        .collection("users")
        .doc(uid)
        .collection("devices")
        .doc(deviceId)
        .get();

    return {
      active: deviceSnapshot.exists,
    };
  });


const removeOwnerDevice =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const rawDeviceId =
      request.data &&
      request.data.deviceId;

    const deviceId =
      typeof rawDeviceId === "string" ?
        rawDeviceId.trim() :
        "";

    if (!validDeviceId(deviceId)) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid device identifier.",
      );
    }

    const ownerRef =
      db.collection("users").doc(uid);

    const deviceRef =
      ownerRef
          .collection("devices")
          .doc(deviceId);

    const lockRef =
      ownerRef
          .collection("internal")
          .doc("device_registration_lock");

    return db.runTransaction(
        async (transaction) => {
          await assertOwnerNotBlocked(db, uid, transaction);
          const lockSnap =
            await transaction.get(
                lockRef,
            );

          const deviceSnap =
            await transaction.get(
                deviceRef,
            );

          if (!deviceSnap.exists) {
            return {
              removed: false,
              deviceId,
            };
          }

          const oldLockData =
            lockSnap.data() || {};

          const oldLockVersion =
            Number.isInteger(
                oldLockData.version,
            ) ?
              oldLockData.version :
              0;

          transaction.set(
              lockRef,
              {
                version:
                  oldLockVersion + 1,

                ownerUid: uid,

                updatedAt:
                  FieldValue.serverTimestamp(),
              },
              {
                merge: true,
              },
          );

          transaction.delete(
              deviceRef,
          );

          return {
            removed: true,
            deviceId,
          };
        },
    );
  });


module.exports = {
  getDeviceEntitlement,
  listOwnerDevices,
  registerOwnerDevice,
  removeOwnerDevice,
  validateOwnerDevice,
};
