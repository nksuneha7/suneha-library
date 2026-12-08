/* eslint-disable require-jsdoc, max-len */

const crypto = require("crypto");
const {setGlobalOptions} = require("firebase-functions/v2");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {initializeApp} = require("firebase-admin/app");
const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");

initializeApp();

setGlobalOptions({
  maxInstances: 10,
});

const db = getFirestore();

const {assertOwnerNotBlocked} = require("./owner_account_guard");

const {
  createExpenseWithLimit,
} = require("./expense_functions");

const {
  ensureOwnerUsername,
} = require("./auto_username_functions");

const {
  enforceRoomCreationLimit,
} = require("./room_functions");

const {
  verifyGooglePlaySubscription,
} = require("./play_billing_functions");

const {reconcileGooglePlaySubscriptionRtdn} = require("./play_billing_rtdn");

const {
  createGooglePlayPlanCatalog,
} = require("./play_catalog_functions");

const {
  listOwnerDevices,
  registerOwnerDevice,
  removeOwnerDevice,
  validateOwnerDevice,
} = require("./device_functions");

const {
  syncStudentSearchIndex,
  ensureStudentSearchIndex,
} = require("./student_search_index_functions");

const phoneAuthFunctions = require("./phone_auth_functions");
const {
  registerOrVerifyStudentAccount,
} = require("./student_profile_functions");
const {
  createStudentLinkCode,
  redeemStudentLinkCode,
  unlinkStudentLibrary,
  getStudentLibraryDashboard,
  scanLibraryAttendanceQr,
} = require("./student_library_functions");
const {
  manageStudentAppDirectory,
  updateOwnerLibraryProfile,
  studentLibraryDirectory,
} = require("./student_directory_functions");

exports.registerOrVerifyStudentAccount = registerOrVerifyStudentAccount;
exports.createStudentLinkCode = createStudentLinkCode;
exports.redeemStudentLinkCode = redeemStudentLinkCode;
exports.unlinkStudentLibrary = unlinkStudentLibrary;
exports.getStudentLibraryDashboard = getStudentLibraryDashboard;
exports.scanLibraryAttendanceQr = scanLibraryAttendanceQr;
exports.manageStudentAppDirectory = manageStudentAppDirectory;
exports.updateOwnerLibraryProfile = updateOwnerLibraryProfile;
exports.studentLibraryDirectory = studentLibraryDirectory;

exports.loginOwnerWithPhonePassword =
  phoneAuthFunctions.loginOwnerWithPhonePassword;
exports.reserveOwnerPhoneLogin =
  phoneAuthFunctions.reserveOwnerPhoneLogin;
exports.updateOwnerLoginPhone =
  phoneAuthFunctions.updateOwnerLoginPhone;

const DEFAULT_LIBRARY_ID = "default_library";

// Ye subscription limit nahi hai.
// Ye Firestore transaction ke liye technical safety ceiling hai.
// Actual customer limit entitlementSnapshot se aayegi.
const MAX_SEATS_PER_SERVER_OPERATION = 400;


function requireAuth(request) {
  const uid = request.auth && request.auth.uid;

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


function positiveInt(value) {
  if (
    typeof value === "number" &&
    Number.isInteger(value) &&
    value > 0
  ) {
    return value;
  }

  if (
    typeof value === "string" &&
    /^\d+$/.test(value.trim())
  ) {
    const parsed = Number.parseInt(value.trim(), 10);
    return parsed > 0 ? parsed : 0;
  }

  return 0;
}


function readPlanLimit(
    snapshot,
    canonicalKey,
    legacyKey,
) {
  const limits = snapshot && snapshot.limits;

  const canonical =
    limits && typeof limits === "object" ?
      limits[canonicalKey] :
      null;

  if (
    canonical &&
    typeof canonical === "object"
  ) {
    const unlimited = canonical.unlimited === true;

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
    snapshot && snapshot[legacyKey];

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


function remaining(limit, current) {
  if (limit.unlimited) {
    return null;
  }

  return Math.max(
      0,
      limit.value - current,
  );
}


function ensureAllows(
    limit,
    current,
    delta,
    reason,
    message,
) {
  if (limit.unlimited) {
    return;
  }

  if (current + delta <= limit.value) {
    return;
  }

  throw new HttpsError(
      "resource-exhausted",
      message,
      {
        reason,
        limit: limit.value,
        current,
        requested: delta,
        remaining: remaining(limit, current),
      },
  );
}


function getSeatEntitlement(subscriptionData) {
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
    totalSeats: readPlanLimit(
        snapshot,
        "totalSeats",
        "maxTotalSeats",
    ),

    maxSeatCreatePerOperation: readPlanLimit(
        snapshot,
        "maxSeatCreatePerOperation",
        "maxSeatCreatePerOperation",
    ),
  };
}
function getStudentEntitlement(subscriptionData) {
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

  /*
   * Canonical schema:
   *
   * entitlementSnapshot
   *   -> limits
   *      -> activeStudents
   *
   * Business meaning in Suneha:
   * This purchased limit controls TOTAL CURRENT STUDENTS
   * (Seat Booked + Demo).
   *
   * We intentionally do NOT use dashboard_stats.activeStudents here.
   */
  const legacyKey =
    Number.isInteger(snapshot.maxActiveStudents) ?
      "maxActiveStudents" :
      "studentLimit";

  return {
    students: readPlanLimit(
        snapshot,
        "activeStudents",
        legacyKey,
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


function refsFor(uid) {
  const ownerRef =
    db.collection("users").doc(uid);

  const subscriptionRef =
    ownerRef
        .collection("subscription")
        .doc("current");

  const libraryRef =
    ownerRef
        .collection("libraries")
        .doc(DEFAULT_LIBRARY_ID);

  const roomsRef =
    libraryRef.collection("rooms");

  const seatsRef =
      libraryRef.collection("seats");

  const studentsRef =
      libraryRef.collection("students");

  const dashboardStatsRef =
    libraryRef
        .collection("dashboard_stats")
        .doc("current");

  /*
   * Common transaction lock.
   *
   * Do devices agar same time seat banayenge,
   * dono isi document ko read/write karenge.
   * Firestore transaction conflict par automatically retry karega.
   */
  const seatLockRef =
      libraryRef
          .collection("entitlement_internal")
          .doc("seat_creation_lock");

  const studentLockRef =
      libraryRef
          .collection("entitlement_internal")
          .doc("student_creation_lock");

  const studentReservationsRef =
      studentLockRef.collection("reservations");

  return {
    subscriptionRef,
    roomsRef,
    seatsRef,
    studentsRef,
    dashboardStatsRef,
    seatLockRef,
    studentLockRef,
    studentReservationsRef,
  };
}


async function readTotalSeatUsage(
    transaction,
    seatsRef,
) {
  const snapshot =
    await transaction.get(
        seatsRef.count(),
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
async function readTotalStudentUsage(
    transaction,
    studentsRef,
) {
  const snapshot =
    await transaction.get(
        studentsRef.count(),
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
exports.reserveStudentCreationSlot =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const studentId =
      cleanText(
          request.data &&
          request.data.studentId,
      );

    if (!studentId) {
      throw new HttpsError(
          "invalid-argument",
          "Student ID is required.",
      );
    }

    if (
      studentId.length > 128 ||
      !/^[A-Za-z0-9_-]+$/.test(studentId)
    ) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid Student ID.",
      );
    }

    const refs = refsFor(uid);

    const studentRef =
      refs.studentsRef.doc(studentId);

    const reservationRef =
      refs.studentReservationsRef.doc(studentId);

    return db.runTransaction(
        async (transaction) => {
          await assertOwnerNotBlocked(db, uid, transaction);
          /*
           * Common lock makes concurrent reservation
           * requests serialize/retry safely.
           */
          const lockSnap =
            await transaction.get(
                refs.studentLockRef,
            );

          const subscriptionSnap =
            await transaction.get(
                refs.subscriptionRef,
            );

          const studentSnap =
            await transaction.get(
                studentRef,
            );

          const reservationSnap =
            await transaction.get(
                reservationRef,
            );

          /*
           * Actual current student documents are authority
           * for Option B usage:
           *
           * Demo + Seat Booked.
           */
          const totalStudentUsage =
            await readTotalStudentUsage(
                transaction,
                refs.studentsRef,
            );

          const now = Timestamp.now();

          /*
           * Reservations stop this race:
           *
           * current = 249
           * Device A requests +1
           * Device B requests +1
           *
           * Both cannot reserve the last slot.
           */
          const activeReservationsSnapshot =
            await transaction.get(
                refs.studentReservationsRef
                    .where(
                        "expiresAt",
                        ">",
                        now,
                    )
                    .count(),
            );

          if (studentSnap.exists) {
            throw new HttpsError(
                "already-exists",
                "Student already exists.",
            );
          }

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

          /*
           * Purchased entitlementSnapshot is authority.
           * LIVE plan is intentionally not read here.
           */
          const entitlement =
            getStudentEntitlement(
                subscriptionData,
            );

          /*
           * Network retry ke case me same active
           * reservation safely return kar do.
           */
          const existingReservation =
            reservationSnap.data() || {};

          const existingExpiry =
            existingReservation.expiresAt;

          if (
            reservationSnap.exists &&
            existingExpiry instanceof Timestamp &&
            existingExpiry.toMillis() >
              now.toMillis() &&
            cleanText(
                existingReservation.token,
            )
          ) {
            return {
              studentId,
              token:
                cleanText(
                    existingReservation.token,
                ),
              expiresAtMillis:
                existingExpiry.toMillis(),
            };
          }

          const activeReservations =
            activeReservationsSnapshot
                .data()
                .count;

          const reservedCount =
            Number.isInteger(
                activeReservations,
            ) &&
            activeReservations >= 0 ?
              activeReservations :
              0;

          const effectiveUsage =
            totalStudentUsage +
            reservedCount;

          ensureAllows(
              entitlement.students,
              effectiveUsage,
              1,
              "student-limit",
              entitlement.students.unlimited ?
                "" :
                `Student limit reached. Your current plan allows up to ${entitlement.students.value} students.`,
          );

          const token =
            crypto.randomUUID();

          /*
           * Reservation auto-stops affecting capacity
           * after 5 minutes if app crashes/fails.
           *
           * Later successful create ke baad hum
           * reservation finalize bhi karenge.
           */
          const expiresAt =
            Timestamp.fromMillis(
                now.toMillis() +
                (5 * 60 * 1000),
            );

          const oldLockData =
            lockSnap.data() || {};

          const oldLockVersion =
            Number.isInteger(
                oldLockData.version,
            ) ?
              oldLockData.version :
              0;

          transaction.set(
              refs.studentLockRef,
              {
                version:
                  oldLockVersion + 1,

                ownerUid: uid,

                libraryId:
                  DEFAULT_LIBRARY_ID,

                updatedAt:
                  FieldValue.serverTimestamp(),
              },
              {
                merge: true,
              },
          );

          transaction.set(
              reservationRef,
              {
                ownerUid: uid,

                libraryId:
                  DEFAULT_LIBRARY_ID,

                studentId,

                token,

                createdAt:
                  FieldValue.serverTimestamp(),

                expiresAt,
              },
          );

          return {
            studentId,

            token,

            expiresAtMillis:
              expiresAt.toMillis(),

            currentStudents:
              totalStudentUsage,

            reservedStudents:
              reservedCount + 1,

            limit:
              entitlement.students.unlimited ?
                null :
                entitlement.students.value,
          };
        },
    );
  });

exports.releaseStudentCreationSlot =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const studentId =
      cleanText(
          request.data &&
          request.data.studentId,
      );

    const token =
      cleanText(
          request.data &&
          request.data.token,
      );

    if (!studentId || !token) {
      throw new HttpsError(
          "invalid-argument",
          "Student reservation details are required.",
      );
    }

    if (
      studentId.length > 128 ||
      !/^[A-Za-z0-9_-]+$/.test(studentId)
    ) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid Student ID.",
      );
    }

    if (token.length > 128) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid student reservation token.",
      );
    }

    const refs = refsFor(uid);

    const reservationRef =
      refs.studentReservationsRef.doc(studentId);

    return db.runTransaction(
        async (transaction) => {
          await assertOwnerNotBlocked(db, uid, transaction);
          const reservationSnap =
            await transaction.get(
                reservationRef,
            );

          /*
           * Reservation may already have expired/been
           * removed. Treat that as successful cleanup.
           */
          if (!reservationSnap.exists) {
            return {
              released: false,
              studentId,
            };
          }

          const reservation =
            reservationSnap.data() || {};

          const validReservation =
            cleanText(reservation.ownerUid) === uid &&
            cleanText(reservation.libraryId) ===
              DEFAULT_LIBRARY_ID &&
            cleanText(reservation.studentId) ===
              studentId &&
            cleanText(reservation.token) === token;

          if (!validReservation) {
            throw new HttpsError(
                "permission-denied",
                "Student reservation could not be released.",
            );
          }

          transaction.delete(
              reservationRef,
          );

          return {
            released: true,
            studentId,
          };
        },
    );
  });

exports.createRoomWithSeats =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const roomName =
      cleanText(
          request.data &&
          request.data.roomName,
      );

    const roomCode =
      cleanText(
          request.data &&
          request.data.roomCode,
      ).toUpperCase();

    const rawStartSeat =
      request.data ? request.data.startSeat : undefined;
    const rawEndSeat =
      request.data ? request.data.endSeat : undefined;
    const hasRangeInput =
      (rawStartSeat !== undefined && rawStartSeat !== null) ||
      (rawEndSeat !== undefined && rawEndSeat !== null);

    let startSeat = 1;
    let endSeat = 0;
    let seatCount = 0;

    if (hasRangeInput) {
      startSeat = positiveInt(rawStartSeat);
      endSeat = positiveInt(rawEndSeat);

      if (startSeat <= 0) {
        throw new HttpsError(
            "invalid-argument",
            "Valid start seat number is required.",
        );
      }

      if (endSeat <= 0) {
        throw new HttpsError(
            "invalid-argument",
            "Valid end seat number is required.",
        );
      }

      if (endSeat < startSeat) {
        throw new HttpsError(
            "invalid-argument",
            "End seat number must be greater than or equal to start seat number.",
        );
      }

      if (endSeat > 1000000) {
        throw new HttpsError(
            "invalid-argument",
            "End seat number is too large.",
        );
      }

      seatCount = (endSeat - startSeat) + 1;
    } else {
      seatCount =
        positiveInt(
            request.data &&
            request.data.seatCount,
        );
      startSeat = 1;
      endSeat = seatCount;
    }

    if (!roomName) {
      throw new HttpsError(
          "invalid-argument",
          "Room name is required.",
      );
    }

    if (!roomCode) {
      throw new HttpsError(
          "invalid-argument",
          "Room code is required.",
      );
    }

    if (seatCount <= 0) {
      throw new HttpsError(
          "invalid-argument",
          "Valid seat range is required.",
      );
    }

    if (
      seatCount >
      MAX_SEATS_PER_SERVER_OPERATION
    ) {
      throw new HttpsError(
          "invalid-argument",
          `Maximum ${MAX_SEATS_PER_SERVER_OPERATION} seats can be created in one server operation.`,
      );
    }

    const refs = refsFor(uid);

    const roomRef =
      refs.roomsRef.doc();

    const result =
      await db.runTransaction(
          async (transaction) => {
            await assertOwnerNotBlocked(db, uid, transaction);
            /*
             * IMPORTANT:
             * Pehle saare reads.
             * Uske baad writes.
             */
            const lockSnap =
              await transaction.get(
                  refs.seatLockRef,
              );

            const subscriptionSnap =
              await transaction.get(
                  refs.subscriptionRef,
              );

            const totalSeatUsage =
              await readTotalSeatUsage(
                  transaction,
                  refs.seatsRef,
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

            await enforceRoomCreationLimit({
              transaction,
              roomsRef: refs.roomsRef,
              subscriptionData,
            });

            /*
             * LIVE plan document read nahi ho raha.
             *
             * Purchased entitlementSnapshot hi authority hai.
             */
            const entitlement =
              getSeatEntitlement(
                  subscriptionData,
              );

            ensureAllows(
                entitlement.maxSeatCreatePerOperation,
                0,
                seatCount,
                "seat-create-operation-limit",
                entitlement
                    .maxSeatCreatePerOperation
                    .unlimited ?
                  "" :
                  `Maximum ${entitlement.maxSeatCreatePerOperation.value} seats can be created in one operation.`,
            );

            const totalRemaining =
              remaining(
                  entitlement.totalSeats,
                  totalSeatUsage,
              );

            ensureAllows(
                entitlement.totalSeats,
                totalSeatUsage,
                seatCount,
                "total-seat-limit",
                totalRemaining === null ?
                  "" :
                  `Seat limit reached. Only ${totalRemaining} seat(s) remaining in your plan.`,
            );

            const now =
              FieldValue.serverTimestamp();

            const oldLockData =
              lockSnap.data() || {};

            const oldLockVersion =
              Number.isInteger(
                  oldLockData.version,
              ) ?
                oldLockData.version :
                0;

            transaction.set(
                refs.seatLockRef,
                {
                  version:
                    oldLockVersion + 1,

                  ownerUid: uid,

                  libraryId:
                    DEFAULT_LIBRARY_ID,

                  updatedAt: now,
                },
                {
                  merge: true,
                },
            );

            transaction.set(
                roomRef,
                {
                  id: roomRef.id,

                  roomName,

                  roomNameLower:
                    roomName.toLowerCase(),

                  roomCode,

                  roomCodeLower:
                    roomCode.toLowerCase(),

                  totalSeats:
                    seatCount,

                  startSeat,

                  endSeat,

                  occupiedSeats: 0,

                  vacantSeats:
                    seatCount,

                  pendingSeats: 0,

                  ownerUid: uid,

                  libraryId:
                    DEFAULT_LIBRARY_ID,

                  createdAt: now,

                  updatedAt: now,
                },
            );

            for (
              let seatNo = startSeat;
              seatNo <= endSeat;
              seatNo += 1
            ) {
              const seatRef =
                refs.seatsRef.doc(
                    `${roomRef.id}_${seatNo}`,
                );

              transaction.set(
                  seatRef,
                  {
                    id: seatRef.id,

                    roomId:
                      roomRef.id,

                    roomName,

                    roomNameLower:
                      roomName
                          .toLowerCase(),

                    roomCode,

                    roomCodeLower:
                      roomCode
                          .toLowerCase(),

                    seatNo,

                    sheetNo:
                      seatNo,

                    seatCode:
                      `${roomCode}-${seatNo}`,

                    seatLabel:
                      `${roomCode}-${seatNo}`,

                    status:
                      "empty",

                    studentId:
                      "",

                    studentName:
                      "",

                    fatherName:
                      "",

                    mobile:
                      "",

                    pendingFee:
                      0,

                    ownerUid:
                      uid,

                    libraryId:
                      DEFAULT_LIBRARY_ID,

                    createdAt:
                      now,

                    updatedAt:
                      now,
                  },
              );
            }

            transaction.set(
                refs.dashboardStatsRef,
                {
                  totalSeats:
                    FieldValue.increment(
                        seatCount,
                    ),

                  availableSeats:
                    FieldValue.increment(
                        seatCount,
                    ),

                  updatedAt:
                    now,
                },
                {
                  merge: true,
                },
            );

            const remainingAfter =
              entitlement
                  .totalSeats
                  .unlimited ?
                null :
                entitlement
                    .totalSeats
                    .value -
                  totalSeatUsage -
                  seatCount;

            return {
              roomId:
                roomRef.id,

              startSeat,

              endSeat,

              createdSeats:
                seatCount,

              totalSeatsAfter:
                totalSeatUsage +
                seatCount,

              remainingSeats:
                remainingAfter,
            };
          },
      );

    return result;
  });


exports.addSeatToRoom =
  onCall(async (request) => {
    const uid = requireAuth(request);
    await assertOwnerNotBlocked(db, uid);

    const roomId =
      cleanText(
          request.data &&
          request.data.roomId,
      );

    if (!roomId) {
      throw new HttpsError(
          "invalid-argument",
          "Room ID is required.",
      );
    }

    const refs =
      refsFor(uid);

    const roomRef =
      refs.roomsRef.doc(roomId);

    const result =
      await db.runTransaction(
          async (transaction) => {
            await assertOwnerNotBlocked(db, uid, transaction);
            const lockSnap =
              await transaction.get(
                  refs.seatLockRef,
              );

            const subscriptionSnap =
              await transaction.get(
                  refs.subscriptionRef,
              );

            const roomSnap =
              await transaction.get(
                  roomRef,
              );

            const totalSeatUsage =
              await readTotalSeatUsage(
                  transaction,
                  refs.seatsRef,
              );


            if (!subscriptionSnap.exists) {
              throw new HttpsError(
                  "permission-denied",
                  "Active subscription not found.",
              );
            }

            if (!roomSnap.exists) {
              throw new HttpsError(
                  "not-found",
                  "Selected room not found.",
              );
            }

            const subscriptionData =
              subscriptionSnap.data() || {};

            ensureActiveSubscription(
                subscriptionData,
            );

            const entitlement =
              getSeatEntitlement(
                  subscriptionData,
              );

            ensureAllows(
                entitlement
                    .maxSeatCreatePerOperation,
                0,
                1,
                "seat-create-operation-limit",
                "Your plan does not allow another seat in this operation.",
            );


            const totalRemaining =
              remaining(
                  entitlement.totalSeats,
                  totalSeatUsage,
              );

            ensureAllows(
                entitlement.totalSeats,
                totalSeatUsage,
                1,
                "total-seat-limit",
                totalRemaining === null ?
                  "" :
                  `Seat limit reached. Only ${totalRemaining} seat(s) remaining in your plan.`,
            );

            /*
             * Existing project deleted seats ke baad
             * next seat number max existing seatNo + 1
             * use karta hai.
             *
             * Wahi behaviour preserve kar rahe hain.
             */
            const maxSeatSnapshot =
              await transaction.get(
                  refs.seatsRef
                      .where(
                          "roomId",
                          "==",
                          roomId,
                      )
                      .orderBy(
                          "seatNo",
                          "desc",
                      )
                      .limit(1),
              );

            let nextSeatNo = 1;

            if (!maxSeatSnapshot.empty) {
              const lastData =
                maxSeatSnapshot
                    .docs[0]
                    .data();

              nextSeatNo =
                positiveInt(
                    lastData.seatNo,
                ) + 1;
            }

            if (nextSeatNo <= 0) {
              throw new HttpsError(
                  "failed-precondition",
                  "Could not assign seat number.",
              );
            }

            const seatRef =
              refs.seatsRef.doc(
                  `${roomId}_${nextSeatNo}`,
              );

            const seatSnap =
              await transaction.get(
                  seatRef,
              );

            if (seatSnap.exists) {
              throw new HttpsError(
                  "already-exists",
                  "This seat already exists.",
              );
            }

            const roomData =
              roomSnap.data() || {};

            const roomName =
              cleanText(
                  roomData.roomName,
              ) || "Room";

            const roomCode =
              cleanText(
                  roomData.roomCode,
              ).toUpperCase();

            const now =
              FieldValue.serverTimestamp();

            const oldLockData =
              lockSnap.data() || {};

            const oldLockVersion =
              Number.isInteger(
                  oldLockData.version,
              ) ?
                oldLockData.version :
                0;

            transaction.set(
                refs.seatLockRef,
                {
                  version:
                    oldLockVersion + 1,

                  ownerUid:
                    uid,

                  libraryId:
                    DEFAULT_LIBRARY_ID,

                  updatedAt:
                    now,
                },
                {
                  merge: true,
                },
            );

            const seatCode =
              roomCode ?
                `${roomCode}-${nextSeatNo}` :
                `S-${nextSeatNo}`;

            transaction.set(
                seatRef,
                {
                  id:
                    seatRef.id,

                  roomId,

                  roomName,

                  roomNameLower:
                    roomName.toLowerCase(),

                  roomCode,

                  roomCodeLower:
                    roomCode.toLowerCase(),

                  seatNo:
                    nextSeatNo,

                  sheetNo:
                    nextSeatNo,

                  seatCode,

                  seatLabel:
                    seatCode,

                  status:
                    "empty",

                  studentId:
                    "",

                  studentName:
                    "",

                  fatherName:
                    "",

                  mobile:
                    "",

                  pendingFee:
                    0,

                  ownerUid:
                    uid,

                  libraryId:
                    DEFAULT_LIBRARY_ID,

                  createdAt:
                    now,

                  updatedAt:
                    now,
                },
            );

            transaction.set(
                roomRef,
                {
                  totalSeats:
                    FieldValue.increment(1),

                  vacantSeats:
                    FieldValue.increment(1),

                  updatedAt:
                    now,
                },
                {
                  merge: true,
                },
            );

            transaction.set(
                refs.dashboardStatsRef,
                {
                  totalSeats:
                    FieldValue.increment(1),

                  availableSeats:
                    FieldValue.increment(1),

                  updatedAt:
                    now,
                },
                {
                  merge: true,
                },
            );

            const remainingAfter =
              entitlement
                  .totalSeats
                  .unlimited ?
                null :
                entitlement
                    .totalSeats
                    .value -
                  totalSeatUsage -
                  1;

            return {
              seatId:
                seatRef.id,

              seatNo:
                nextSeatNo,

              roomId,

              totalSeatsAfter:
                totalSeatUsage + 1,

              remainingSeats:
                remainingAfter,
            };
          },
      );

    return result;
  });

exports.createExpenseWithLimit =
    createExpenseWithLimit;

exports.registerOwnerDevice =
        registerOwnerDevice;

exports.listOwnerDevices =
        listOwnerDevices;

exports.removeOwnerDevice =
        removeOwnerDevice;

exports.validateOwnerDevice =
        validateOwnerDevice;

exports.verifyGooglePlaySubscription =
    verifyGooglePlaySubscription;
exports.reconcileGooglePlaySubscriptionRtdn = reconcileGooglePlaySubscriptionRtdn;

exports.createGooglePlayPlanCatalog =
    createGooglePlayPlanCatalog;

exports.syncStudentSearchIndex =
    syncStudentSearchIndex;

exports.ensureStudentSearchIndex =
    ensureStudentSearchIndex;

exports.initializeFirstFreeSubscription =
    require("./first_free_trial_functions").initializeFirstFreeSubscription;

exports.ensureOwnerUsername =
    ensureOwnerUsername;
