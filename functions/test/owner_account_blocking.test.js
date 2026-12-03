/* eslint-disable require-jsdoc, max-len */
const {test} = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const firestore = require("firebase-admin/firestore");
const {assertOwnerNotBlocked} = require("../owner_account_guard");

let status = "blocked";
let exists = true;
const reads = [];
let deviceDocuments = [];
let validatedDeviceExists = false;
let deviceMutations = 0;
const db = {
  doc: (path) => ({path, get: async () => {
    reads.push(path);
    return {exists, data: () => ({status})};
  }}),
  runTransaction: async (callback) => callback({
    get: async (ref) => ref.get(),
  }),
  collection: (name) => ({
    doc: (uid) => ({
      collection: (child) => ({
        get: async () => {
          reads.push(`${name}/${uid}/${child}`);
          return {docs: deviceDocuments};
        },
        doc: (deviceId) => ({
          get: async () => {
            reads.push(`${name}/${uid}/${child}/${deviceId}`);
            return {exists: validatedDeviceExists};
          },
          set: async () => {
            deviceMutations++;
          },
          delete: async () => {
            deviceMutations++;
          },
        }),
      }),
    }),
  }),
};

// Substitute only Firestore access; execute the real callable handlers.
const originalLoad = Module._load;
Module._load = function(id, ...args) {
  if (id === "firebase-admin/firestore") return {...firestore, getFirestore: () => db};
  return originalLoad.call(this, id, ...args);
};
let functions;
try {
  functions = require("../index");
} finally {
  Module._load = originalLoad;
}

const ownerCallables = [
  "reserveStudentCreationSlot", "releaseStudentCreationSlot",
  "createRoomWithSeats", "addSeatToRoom", "createExpenseWithLimit",
  "registerOwnerDevice", "listOwnerDevices", "removeOwnerDevice",
  "validateOwnerDevice",
  "verifyGooglePlaySubscription",
  "ensureStudentSearchIndex", "initializeFirstFreeSubscription",
];

test("P1-01: every owner callable rejects blocked tokens before business access", async () => {
  status = "blocked";
  exists = true;
  for (const name of ownerCallables) {
    reads.length = 0;
    await assert.rejects(functions[name].run({auth: {uid: "blocked-owner"}, data: {}}),
        (error) => error.code === "permission-denied" && error.details.reason === "account-blocked",
        name);
    assert.deepEqual(reads, ["users/blocked-owner"], name);
  }
});

test("P1-01: all owner callables still require authentication", async () => {
  for (const name of ownerCallables) {
    reads.length = 0;
    await assert.rejects(functions[name].run({data: {}}), {code: "unauthenticated"}, name);
    assert.deepEqual(reads, []);
  }
});

test("P1-01: guard allows active, absent, missing-status and unrelated statuses", async () => {
  exists = true;
  for (const value of ["active", undefined, "disabled", "rejected", "suspended"]) {
    status = value;
    await assertOwnerNotBlocked(db, "signup-owner");
  }
  exists = false;
  status = "blocked";
  await assertOwnerNotBlocked(db, "signup-owner");
});

test("P1-01: transaction guard rechecks status after an entry check", async () => {
  exists = true;
  status = "active";
  await assertOwnerNotBlocked(db, "owner");
  status = "blocked";
  let transactionReads = 0;
  await assert.rejects(assertOwnerNotBlocked(db, "owner", {
    get: async (ref) => {
      transactionReads++;
      return ref.get();
    },
  }), {code: "permission-denied"});
  assert.equal(transactionReads, 1);
});

test("P1-01: status read failures fail closed", async () => {
  await assert.rejects(assertOwnerNotBlocked({doc: () => ({get: async () => {
    throw new Error("Firestore unavailable");
  }})}, "owner"), /Firestore unavailable/);
});

test("listOwnerDevices returns only the authenticated owner's safe fields", async () => {
  exists = true;
  status = "active";
  deviceDocuments = [{
    id: "device-a",
    data: () => ({
      deviceName: "Nokia C21 Plus",
      manufacturer: "Nokia",
      model: "C21 Plus",
      platform: "Android",
      appVersion: "1.0.0",
      lastSeenAt: firestore.Timestamp.fromMillis(1000),
      ownerUid: "must-not-leak",
      privateToken: "must-not-leak",
    }),
  }];
  reads.length = 0;

  const result = await functions.listOwnerDevices.run({
    auth: {uid: "owner-a"},
    data: {},
  });

  assert.deepEqual(reads, ["users/owner-a", "users/owner-a/devices"]);
  assert.deepEqual(result, {devices: [{
    deviceId: "device-a",
    deviceName: "Nokia C21 Plus",
    manufacturer: "Nokia",
    model: "C21 Plus",
    platform: "Android",
    appVersion: "1.0.0",
    lastSeenAtMillis: 1000,
  }]});
});

test("validateOwnerDevice uses only auth UID and returns active without writes", async () => {
  exists = true;
  status = "active";
  validatedDeviceExists = true;
  deviceMutations = 0;
  reads.length = 0;

  const result = await functions.validateOwnerDevice.run({
    auth: {uid: "owner-a"},
    data: {
      deviceId: "device_123456789",
      uid: "another-owner",
    },
  });

  assert.deepEqual(result, {active: true});
  assert.deepEqual(reads, [
    "users/owner-a",
    "users/owner-a/devices/device_123456789",
  ]);
  assert.equal(deviceMutations, 0);
});

test("validateOwnerDevice returns inactive for a missing device", async () => {
  exists = true;
  status = "active";
  validatedDeviceExists = false;
  deviceMutations = 0;
  reads.length = 0;

  const result = await functions.validateOwnerDevice.run({
    auth: {uid: "owner-a"},
    data: {deviceId: "device_123456789"},
  });

  assert.deepEqual(result, {active: false});
  assert.deepEqual(reads, [
    "users/owner-a",
    "users/owner-a/devices/device_123456789",
  ]);
  assert.equal(deviceMutations, 0);
});
