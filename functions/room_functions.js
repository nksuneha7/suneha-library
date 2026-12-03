/* eslint-disable require-jsdoc, max-len */

const {
  HttpsError,
} = require("firebase-functions/v2/https");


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


function getRoomEntitlement(subscriptionData) {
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
    rooms: readPlanLimit(
        snapshot,
        "rooms",
        "maxRooms",
    ),
  };
}


async function readTotalRoomUsage(
    transaction,
    roomsRef,
) {
  const snapshot =
    await transaction.get(
        roomsRef.count(),
    );

  const value =
    snapshot.data().count;

  return (
    Number.isInteger(value) &&
    value >= 0
  ) ?
    value :
    0;
}


async function enforceRoomCreationLimit({
  transaction,
  roomsRef,
  subscriptionData,
}) {
  const entitlement =
    getRoomEntitlement(
        subscriptionData,
    );

  const currentRooms =
    await readTotalRoomUsage(
        transaction,
        roomsRef,
    );

  const limit =
    entitlement.rooms;

  if (
    !limit.unlimited &&
    currentRooms + 1 > limit.value
  ) {
    throw new HttpsError(
        "resource-exhausted",
        `Room limit reached. Your plan allows maximum ${limit.value} room(s).`,
        {
          reason: "room-limit",
          limit: limit.value,
          current: currentRooms,
          requested: 1,
          remaining: Math.max(
              0,
              limit.value - currentRooms,
          ),
        },
    );
  }

  return {
    currentRooms,
    roomsAfter:
      currentRooms + 1,
    unlimited:
      limit.unlimited,
    limit:
      limit.unlimited ?
        null :
        limit.value,
  };
}


module.exports = {
  getRoomEntitlement,
  readTotalRoomUsage,
  enforceRoomCreationLimit,
};
