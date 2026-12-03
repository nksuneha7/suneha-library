/* eslint-disable */

process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";

const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {
  getFirestore,
  Timestamp,
} = require("firebase-admin/firestore");

const PROJECT_ID = "my123-99994";

const TEST_EMAIL = "seat-test@suneha.local";
const TEST_PASSWORD = "Test@123456";

initializeApp({
  projectId: PROJECT_ID,
});

const auth = getAuth();
const db = getFirestore();

const unlimited = () => ({
  unlimited: true,
  value: 0,
});

const finite = (value) => ({
  unlimited: false,
  value,
});

async function main() {
  let user;

  try {
    user = await auth.getUserByEmail(TEST_EMAIL);

    await auth.updateUser(user.uid, {
      password: TEST_PASSWORD,
      emailVerified: true,
      displayName: "Seat Test Owner",
    });
  } catch (error) {
    if (error.code !== "auth/user-not-found") {
      throw error;
    }

    user = await auth.createUser({
      email: TEST_EMAIL,
      password: TEST_PASSWORD,
      emailVerified: true,
      displayName: "Seat Test Owner",
    });
  }

  const uid = user.uid;

  const now = Timestamp.now();

  const endDate = Timestamp.fromDate(
    new Date(
        Date.now() +
        (365 * 24 * 60 * 60 * 1000),
    ),
  );

  const entitlementSnapshot = {
    planId: "local-seat-test",
    planName: "Local Seat Test",
    planType: "paid",

    schemaVersion: 3,
    planVersion: 1,

    status: "active",
    billingCycle: "monthly",

    startDate: now,
    endDate,

    trialDays: 0,

    limits: {
     activeStudents: finite(3),
     rooms: finite(3),

      // MAIN GLOBAL SEAT LIMIT
      totalSeats: finite(100),

      shifts: unlimited(),
      devices: finite(1),

      expenseEntriesPerMonth: finite(3),
      feePaymentsPerMonth: unlimited(),

      // App schema abhi field expect karta hai,
      // lekin backend is per-room limit ko use nahi karega.
      maxSeatsPerRoom: unlimited(),

      // Ek operation mein maximum 20 seats.
      maxSeatCreatePerOperation: finite(20),
    },

    features: {},
    fairUse: {},

    createdAt: now,
    updatedAt: now,
  };

  await db
      .collection("users")
      .doc(uid)
      .set(
        {
          uid,
          email: TEST_EMAIL,
          emailLower: TEST_EMAIL,
          ownerName: "Seat Test Owner",
          libraryOwnerName: "Seat Test Owner",
          libraryName: "Seat Test Library",

          status: "active",

          emailVerified: true,
          phoneVerified: false,

          isLibrarySetupComplete: true,

          createdAt: now,
          updatedAt: now,
        },
        {
          merge: true,
        },
      );

  await db
      .collection("users")
      .doc(uid)
      .collection("libraries")
      .doc("default_library")
      .set(
        {
          id: "default_library",
          ownerUid: uid,
          libraryName: "Seat Test Library",
          createdAt: now,
          updatedAt: now,
        },
        {
          merge: true,
        },
      );

  await db
      .collection("users")
      .doc(uid)
      .collection("subscription")
      .doc("current")
      .set({
        "ownerUid": uid,
        "planId": "local-seat-test",
        "planName": "Local Seat Test",
        "planVersion": 1,
        "schemaVersion": 3,

        "status": "active",
        "billingCycle": "monthly",

        "startDate": now,
        "endDate": endDate,

        "entitlementSnapshot":
            entitlementSnapshot,

        "createdAt": now,
        "updatedAt": now,
      });

  console.log("");
  console.log("=============================");
  console.log("LOCAL TEST ACCOUNT READY");
  console.log("=============================");
  console.log(`UID: ${uid}`);
  console.log(`Email: ${TEST_EMAIL}`);
  console.log(`Password: ${TEST_PASSWORD}`);
  console.log("");
  console.log("Total seat limit: 100");
  console.log("Per-room limit: NONE");
  console.log("Per-operation limit: 20");
  console.log("Expense limit: 3 / billing month");
  console.log("Room limit: 3");
  console.log("=============================");
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
      console.error(error);
      process.exit(1);
    });