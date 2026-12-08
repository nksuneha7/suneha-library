/* eslint-disable require-jsdoc, max-len */
"use strict";

const {test} = require("node:test");
const assert = require("node:assert/strict");
const {Timestamp} = require("firebase-admin/firestore");
const {MemoryStore} = require("./helpers/security_memory_store");
const {
  createRegisterOrVerifyStudentAccountHandler,
} = require("../student_profile_functions")._test;
const {
  createCreateStudentLinkCodeHandler,
  createRedeemStudentLinkCodeHandler,
  createUnlinkStudentLibraryHandler,
  createScanLibraryAttendanceQrHandler,
  createGetStudentLibraryDashboardHandler,
} = require("../student_library_functions")._test;
const {
  derivePublicLibraryId,
  createManageStudentAppDirectoryHandler,
  createUpdateOwnerLibraryProfileHandler,
  createStudentLibraryDirectoryHandler,
} = require("../student_directory_functions")._test;

let autoDocSeq = 0;

function wrapStoreWithQueries(store) {
  return {
    doc: (path) => ({
      id: path.slice(path.lastIndexOf("/") + 1),
      path,
      kind: "document",
      get: async () => {
        const val = store.read(path);
        return {
          id: path.slice(path.lastIndexOf("/") + 1),
          exists: val !== undefined,
          data: () => val,
        };
      },
      set: async (data, opts) => {
        const prev = store.read(path);
        const next = opts && opts.merge && prev ?
          {...prev, ...structuredClone(data)} :
          structuredClone(data);
        store.seed(path, next);
      },
    }),
    seed: (path, data) => store.seed(path, data),
    read: (path) => store.read(path),
    runTransaction: (cb) => store.runTransaction(cb),
    collection: (colPath) => {
      const filters = [];
      const chain = {
        doc: (docId) => {
          autoDocSeq += 1;
          const id = docId || `auto_${autoDocSeq}`;
          const fullPath = `${colPath}/${id}`;
          return {
            id,
            path: fullPath,
            kind: "document",
            get: async () => {
              const val = store.read(fullPath);
              return {
                id,
                exists: val !== undefined,
                data: () => val,
              };
            },
          };
        },
        where: (field, op, val) => {
          filters.push({field, op, val});
          return chain;
        },
        get: async () => {
          const docs = [];
          for (const [key, data] of store.records.entries()) {
            const parent = key.slice(0, key.lastIndexOf("/"));
            if (parent !== colPath) continue;
            const match = filters.every((f) =>
              f.op === "==" && data[f.field] === f.val,
            );
            if (!match) continue;
            docs.push({
              id: key.slice(key.lastIndexOf("/") + 1),
              exists: true,
              data: () => structuredClone(data),
            });
          }
          return {docs, size: docs.length};
        },
      };
      return chain;
    },
  };
}

function makeAuthDouble() {
  const records = new Map();
  return {
    getUser: async (uid) => records.get(uid) || {
      uid,
      email: `${uid}@student.test`,
      displayName: "Rahul Student",
      photoURL: "",
      customClaims: {},
    },
    setCustomUserClaims: async (uid, claims) => {
      const existing = records.get(uid) || {uid};
      existing.customClaims = structuredClone(claims);
      records.set(uid, existing);
    },
  };
}

function seedActiveOwnerLibrary(store, ownerUid, nowMs) {
  store.seed(`users/${ownerUid}`, {uid: ownerUid, status: "active"});
  store.seed(`users/${ownerUid}/profile/main`, {
    libraryName: "Suneha Study Hub",
    phone: "9876543210",
    username: "SUN00001",
  });
  store.seed(`users/${ownerUid}/subscription/current`, {
    status: "active",
    endDate: Timestamp.fromMillis(nowMs + 30 * 86400000),
  });
  store.seed(`users/${ownerUid}/libraries/default_library`, {
    libraryName: "Suneha Study Hub",
  });
  store.seed(`users/${ownerUid}/libraries/default_library/students/stu_1`, {
    studentCode: "STD-0001",
    studentName: "Rahul Kumar",
    shiftId: "morning",
    shiftName: "Morning",
    shiftStartTime: "06:00 AM",
    shiftEndTime: "12:00 PM",
    roomId: "room_1",
    roomName: "Hall A",
    seatId: "A-04",
    seatDocId: "room_1_4",
    studentType: "booked",
    feeAmount: 800,
    currentCycleFee: 800,
    pendingFee: 0,
    nextDueDate: Timestamp.fromMillis(nowMs + 15 * 86400000),
    createdAt: Timestamp.fromMillis(nowMs - 10 * 86400000),
  });
  store.seed(
      `users/${ownerUid}/libraries/default_library/attendance_settings/config`,
      {
        ownerUid,
        libraryId: "default_library",
        qrSecret: "SecretKey987654",
        qrVersion: 1,
        qrMode: "printed_simple",
        allowedRadiusMeters: 100,
        minCheckoutGapMinutes: 10,
        allowMultipleSessionsPerDay: true,
      },
  );
}

test("blocks owner from registering student profile and keeps namespaces isolated", async () => {
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  store.seed("users/owner_1", {uid: "owner_1"});

  const registerStudent = createRegisterOrVerifyStudentAccountHandler({
    firestore: store,
    firebaseAuth: auth,
  });

  await assert.rejects(
      registerStudent({auth: {uid: "owner_1", token: {}}}),
      {code: "permission-denied"},
  );

  const created = await registerStudent({auth: {uid: "student_1", token: {}}});
  assert.equal(created.globalStudentCode, "SNH-0001");
  assert.equal(created.role, "student");
});

test("links student via 6-digit code, enforces cooldown, checks in and checks out via QR", async () => {
  let currentMs = Date.UTC(2026, 11, 3, 1, 0, 0); // 06:30 AM IST on 2026-12-03
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  seedActiveOwnerLibrary(store, "owner_1", currentMs);

  const registerStudent = createRegisterOrVerifyStudentAccountHandler({
    firestore: store,
    firebaseAuth: auth,
  });
  await registerStudent({auth: {uid: "student_1", token: {}}});

  const createCode = createCreateStudentLinkCodeHandler({
    firestore: store,
    firebaseAuth: auth,
    assertNotBlocked: async () => {},
    now: () => currentMs,
    randomInt: () => 482910,
  });
  const redeemCode = createRedeemStudentLinkCodeHandler({
    firestore: store,
    now: () => currentMs,
  });
  const scanQr = createScanLibraryAttendanceQrHandler({
    firestore: store,
    now: () => currentMs,
  });
  const getDashboard = createGetStudentLibraryDashboardHandler({
    firestore: store,
    now: () => currentMs,
  });
  const unlink = createUnlinkStudentLibraryHandler({
    firestore: store,
    firebaseAuth: auth,
  });

  // Owner creates 6-digit link code
  const linkInfo = await createCode({
    auth: {uid: "owner_1", token: {}},
    data: {studentId: "stu_1"},
  });
  assert.equal(linkInfo.code, "482910");

  // Wrong code rejected cleanly
  await assert.rejects(
      redeemCode({auth: {uid: "student_1", token: {}}, data: {code: "999999"}}),
      {code: "not-found"},
  );

  // Student redeems valid code
  const redeemed = await redeemCode({
    auth: {uid: "student_1", token: {}},
    data: {code: "482910"},
  });
  assert.equal(redeemed.linked, true);
  assert.equal(redeemed.linkedLibraryStudentCode, "STD-0001");

  // Re-use of same code rejected
  await assert.rejects(
      redeemCode({auth: {uid: "student_1", token: {}}, data: {code: "482910"}}),
      {code: "failed-precondition"},
  );

  // 1st QR Scan -> Check-In (also Trust-On-First-Use binds this primary phone)
  const qrPayload =
    "suneha://attendance?lib=owner_1&lid=default_library&v=1&k=SecretKey987654&m=printed_simple";
  const checkInRes = await scanQr({
    auth: {uid: "student_1", token: {}},
    data: {
      qrData: qrPayload,
      deviceId: "android_device_primary_01",
      deviceLabel: "Samsung M34",
    },
  });
  assert.equal(checkInRes.action, "checked_in");
  assert.equal(checkInRes.dateKey, "2026-12-03");
  assert.equal(checkInRes.record.checkState, "inside");

  // Summary updated accurately
  const summaryAfterIn = store.read(
      "users/owner_1/libraries/default_library/attendance_daily_summary/2026-12-03",
  );
  assert.equal(summaryAfterIn.presentCount, 1);
  assert.equal(summaryAfterIn.insideCount, 1);

  // Immediate rescan within 10m cooldown blocked cleanly
  currentMs += 2 * 60 * 1000;
  await assert.rejects(
      scanQr({
        auth: {uid: "student_1", token: {}},
        data: {
          qrData: qrPayload,
          deviceId: "android_device_primary_01",
          deviceLabel: "Samsung M34",
        },
      }),
      {code: "failed-precondition"},
  );

  // Advance 2 hours 15 min -> 2nd Scan -> Check-Out
  currentMs += 133 * 60 * 1000;
  const checkOutRes = await scanQr({
    auth: {uid: "student_1", token: {}},
    data: {
      qrData: qrPayload,
      deviceId: "android_device_primary_01",
      deviceLabel: "Samsung M34",
    },
  });
  assert.equal(checkOutRes.action, "checked_out");
  assert.equal(checkOutRes.record.checkState, "checked_out");
  assert.equal(checkOutRes.record.totalDurationMinutes, 135);

  const summaryAfterOut = store.read(
      "users/owner_1/libraries/default_library/attendance_daily_summary/2026-12-03",
  );
  assert.equal(summaryAfterOut.insideCount, 0);
  assert.equal(summaryAfterOut.checkedOutCount, 1);

  // Student dashboard returns membership + attendance month records without qrSecret
  const dash = await getDashboard({
    auth: {uid: "student_1", token: {}},
    data: {monthKey: "2026-12"},
  });
  assert.equal(dash.linked, true);
  assert.equal(dash.membership.libraryName, "Suneha Study Hub");
  assert.equal(dash.membership.seatNumber, "A-04");
  assert.equal(dash.monthRecords.length, 1);
  assert.equal(dash.scanPolicy.qrSecret, undefined);

  // Owner unlinks cleanly
  await unlink({
    auth: {uid: "owner_1", token: {}},
    data: {studentId: "stu_1"},
  });
  const dashAfterUnlink = await getDashboard({
    auth: {uid: "student_1", token: {}},
    data: {},
  });
  assert.equal(dashAfterUnlink.linked, false);
});

test("enforces printed_gps radius check when library enables GPS verification", async () => {
  const nowMs = Date.UTC(2026, 11, 3, 2, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  seedActiveOwnerLibrary(store, "owner_1", nowMs);
  store.seed(
      "users/owner_1/libraries/default_library/attendance_settings/config",
      {
        ownerUid: "owner_1",
        libraryId: "default_library",
        qrSecret: "GpsSecret12345",
        qrVersion: 2,
        qrMode: "printed_gps",
        allowedRadiusMeters: 100,
        minCheckoutGapMinutes: 10,
        allowMultipleSessionsPerDay: true,
        libraryLat: 28.6139,
        libraryLng: 77.2090,
      },
  );
  store.seed("student_profiles/student_1", {
    studentUid: "student_1",
    globalStudentCode: "SNH-0001",
    role: "student",
    linkedLibraryOwnerUid: "owner_1",
    linkedLibraryStudentDocId: "stu_1",
  });
  store.seed("users/owner_1/libraries/default_library/student_app_links/stu_1", {
    studentAuthUid: "student_1",
  });

  const scanQr = createScanLibraryAttendanceQrHandler({
    firestore: store,
    now: () => nowMs,
  });
  const qrPayload =
    "suneha://attendance?lib=owner_1&lid=default_library&v=2&k=GpsSecret12345&m=printed_gps";

  // Far away location (~1.5 km) rejected
  await assert.rejects(
      scanQr({
        auth: {uid: "student_1", token: {}},
        data: {
          qrData: qrPayload,
          lat: 28.6280,
          lng: 77.2090,
          deviceId: "android_device_gps_01",
          deviceLabel: "Redmi Note 13",
        },
      }),
      {code: "permission-denied"},
  );

  // Inside 100m radius succeeds
  const ok = await scanQr({
    auth: {uid: "student_1", token: {}},
    data: {
      qrData: qrPayload,
      lat: 28.6140,
      lng: 77.2091,
      deviceId: "android_device_gps_01",
      deviceLabel: "Redmi Note 13",
    },
  });
  assert.equal(ok.action, "checked_in");
});

test("publishes real library safely, isolates join requests per student, and links on owner approval", async () => {
  const nowMs = Date.UTC(2026, 11, 3, 6, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  seedActiveOwnerLibrary(store, "owner_1", nowMs);
  store.seed("users/owner_1/libraries/default_library/shifts/shift_m", {
    shiftName: "Morning",
    startTime: "06:00 AM",
    endTime: "12:00 PM",
    monthlyFee: 800,
    isActive: true,
  });
  store.seed("users/owner_1/libraries/default_library/dashboard_stats/current", {
    totalSeats: 40,
    availableSeats: 12,
  });
  store.seed("users/owner_1", {
    libraryName: "Suneha Central Library",
    mobile: "9988776655",
    address: {
      street: "Tonk Road",
      town: "Jaipur",
      state: "Rajasthan",
      pincode: "302015",
    },
  });

  store.seed("student_profiles/student_1", {
    studentUid: "student_1",
    globalStudentCode: "SNH-0001",
    email: "s1@student.test",
    displayName: "Rahul",
    role: "student",
  });
  store.seed("student_profiles/student_2", {
    studentUid: "student_2",
    globalStudentCode: "SNH-0002",
    email: "s2@student.test",
    displayName: "Aman",
    role: "student",
  });

  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    now: () => nowMs,
  });
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => nowMs,
  });

  // Owner getSetup pre-fills nested address map & phone cleanly
  const initialSetup = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(initialSetup.city, "Jaipur");
  assert.equal(initialSetup.state, "Rajasthan");
  assert.equal(initialSetup.pincode, "302015");
  assert.equal(initialSetup.address, "Tonk Road");
  assert.equal(initialSetup.contactPhone, "9876543210");

  // Owner publishes library listing with GPS coordinates
  const saveRes = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      acceptingJoinRequests: true,
      name: "Suneha Central Library",
      city: "Jaipur",
      address: "Tonk Road",
      pincode: "302015",
      lat: 26.85,
      lng: 75.80,
      facilities: ["Wi-Fi", "AC"],
      monthlyFee: 800,
    },
  });
  assert.equal(saveRes.saved, true);
  assert.equal(saveRes.isPublished, true);

  const publicId = derivePublicLibraryId("owner_1");
  const pubDoc = store.read(`public_libraries/${publicId}`);
  assert.equal(pubDoc.name, "Suneha Central Library");
  assert.equal(pubDoc.ownerUid, undefined);
  assert.equal(pubDoc.availableSeats, 12);

  // Student 1 submits join request
  const req1Res = await studentDir({
    auth: {uid: "student_1", token: {}},
    data: {
      action: "submitJoinRequest",
      publicLibraryId: publicId,
      studentName: "Rahul Kumar",
      studentPhone: "9876543210",
      requestedShift: "Morning",
      notes: "Need window seat",
    },
  });
  assert.equal(req1Res.request.status, "pending");

  // Owner listJoinRequests returns Student 1's request via server action
  const ownerReqs = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {action: "listJoinRequests"},
  });
  assert.equal(ownerReqs.requests.length, 1);
  assert.equal(ownerReqs.requests[0].studentName, "Rahul Kumar");

  // Duplicate pending request by same student blocked
  await assert.rejects(
      studentDir({
        auth: {uid: "student_1", token: {}},
        data: {
          action: "submitJoinRequest",
          publicLibraryId: publicId,
          studentName: "Rahul Kumar",
          studentPhone: "9876543210",
        },
      }),
      {code: "already-exists"},
  );

  // Student 2 cannot cancel Student 1's join request
  await assert.rejects(
      studentDir({
        auth: {uid: "student_2", token: {}},
        data: {action: "cancelJoinRequest", requestId: req1Res.request.id},
      }),
      {code: "permission-denied"},
  );

  // Student 2 sees 0 requests when listing their own requests
  const list2 = await studentDir({
    auth: {uid: "student_2", token: {}},
    data: {action: "listMyJoinRequests"},
  });
  assert.equal(list2.requests.length, 0);

  // Owner admits Student 1 in AddStudentScreen -> approveJoinRequest links atomically
  store.seed("users/owner_1/libraries/default_library/dashboard_stats/current", {
    totalSeats: 40,
    availableSeats: 11,
  });
  const approveRes = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {
      action: "approveJoinRequest",
      requestId: req1Res.request.id,
      studentId: "stu_1",
    },
  });
  assert.equal(approveRes.approved, true);
  assert.equal(approveRes.studentCode, "STD-0001");

  const updatedProfile = store.read("student_profiles/student_1");
  assert.equal(updatedProfile.linkedLibraryStudentDocId, "stu_1");
  assert.equal(store.read(`public_libraries/${publicId}`).availableSeats, 11);

  // Already linked student cannot submit another join request
  await assert.rejects(
      studentDir({
        auth: {uid: "student_1", token: {}},
        data: {
          action: "submitJoinRequest",
          publicLibraryId: publicId,
          studentName: "Rahul Kumar",
          studentPhone: "9876543210",
        },
      }),
      {code: "failed-precondition"},
  );
});

test("enforces Super Admin plan access, auto-hides on subscription expiry keeping data safe, and auto-restores on renewal", async () => {
  let currentMs = Date.UTC(2026, 11, 3, 6, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();

  seedActiveOwnerLibrary(store, "owner_plan", currentMs);
  store.seed("plans/basic", {name: "Basic Plan", features: {studentApp: false}});
  store.seed("plans/pro", {name: "Pro Plan", features: {studentApp: true}});
  store.seed("users/owner_plan/subscription/current", {
    planId: "basic",
    planName: "Basic Plan",
    status: "active",
    endDate: Timestamp.fromMillis(currentMs + 30 * 86400000),
  });

  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    now: () => currentMs,
  });
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => currentMs,
  });

  // getSetup succeeds cleanly even when plan does not include Student App
  const basicSetup = await manageDir({
    auth: {uid: "owner_plan", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(basicSetup.subscriptionActive, true);
  assert.equal(basicSetup.planIncludesStudentApp, false);

  // Publishing under a plan without Student App is blocked
  await assert.rejects(
      manageDir({
        auth: {uid: "owner_plan", token: {}},
        data: {
          action: "saveListing",
          isPublished: true,
          name: "Metro Study Zone",
          city: "Patna",
        },
      }),
      {code: "failed-precondition"},
  );

  // Super Admin enables Student App on owner's plan (or owner upgrades to Pro)
  store.seed("users/owner_plan/subscription/current", {
    planId: "pro",
    planName: "Pro Plan",
    status: "active",
    endDate: Timestamp.fromMillis(currentMs + 30 * 86400000),
  });

  await manageDir({
    auth: {uid: "owner_plan", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Metro Study Zone",
      city: "Patna",
      address: "Boring Road",
      pincode: "800001",
      lat: 25.612,
      lng: 85.118,
      facilities: ["Wi-Fi", "Air conditioning"],
      monthlyFee: 900,
    },
  });

  const publicId = derivePublicLibraryId("owner_plan");

  // Guest/unauthenticated student searches by GPS + multi-word query & finds it
  const search1 = await studentDir({
    auth: null,
    data: {
      action: "searchLibraries",
      query: "patna ac",
      studentLat: 25.61,
      studentLng: 85.12,
    },
  });
  assert.equal(search1.libraries.length, 1);
  assert.equal(search1.libraries[0].name, "Metro Study Zone");
  assert.equal(typeof search1.libraries[0].distanceKm, "number");

  // Subscription expires (35 days later) -> automatically hidden from Student App search
  currentMs += 35 * 86400000;
  const searchExpired = await studentDir({
    auth: null,
    data: {action: "searchLibraries", studentLat: 25.61, studentLng: 85.12},
  });
  assert.equal(searchExpired.libraries.length, 0);
  assert.equal(store.read(`public_libraries/${publicId}`).searchVisible, false);

  // Saved owner listing data remains 100% preserved inside owner's config
  const expiredSetup = await manageDir({
    auth: {uid: "owner_plan", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(expiredSetup.subscriptionActive, false);
  assert.equal(expiredSetup.name, "Metro Study Zone");
  assert.equal(expiredSetup.pincode, "800001");

  // Owner renews subscription -> automatically reappears in search without saving again!
  store.seed("users/owner_plan/subscription/current", {
    planId: "pro",
    planName: "Pro Plan",
    status: "active",
    endDate: Timestamp.fromMillis(currentMs + 30 * 86400000),
  });
  const searchRenewed = await studentDir({
    auth: null,
    data: {action: "searchLibraries", studentLat: 25.61, studentLng: 85.12},
  });
  assert.equal(searchRenewed.libraries.length, 1);
  assert.equal(searchRenewed.libraries[0].name, "Metro Study Zone");
  assert.equal(store.read(`public_libraries/${publicId}`).searchVisible, true);
});

test("exposes shifts, rooms, schedule-aware vacant seats, exact prices, and student photo across setup, search, join request, and approve", async () => {
  const nowMs = Date.UTC(2026, 11, 3, 9, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();

  seedActiveOwnerLibrary(store, "owner_inv", nowMs);
  store.seed("plans/pro", {name: "Pro Plan", features: {studentApp: true}});
  store.seed("users/owner_inv/subscription/current", {
    planId: "pro",
    planName: "Pro Plan",
    status: "active",
    endDate: Timestamp.fromMillis(nowMs + 30 * 86400000),
  });
  store.seed("users/owner_inv/libraries/default_library/shifts/shift_morn", {
    id: "shift_morn",
    shiftName: "Morning",
    startTime: "06:00 AM",
    endTime: "12:00 PM",
    defaultMonthlyFee: 700,
    defaultBillingCycleDays: 30,
    isActive: true,
  });
  store.seed("users/owner_inv/libraries/default_library/shifts/shift_eve", {
    id: "shift_eve",
    shiftName: "Evening",
    startTime: "02:00 PM",
    endTime: "08:00 PM",
    defaultMonthlyFee: 550,
    defaultBillingCycleDays: 30,
    isActive: true,
  });
  store.seed("users/owner_inv/libraries/default_library/rooms/room_a", {
    id: "room_a",
    roomName: "Main Hall",
    roomCode: "A",
    totalSeats: 2,
    vacantSeats: 1,
  });
  store.seed("users/owner_inv/libraries/default_library/seats/room_a_1", {
    id: "room_a_1",
    roomId: "room_a",
    roomName: "Main Hall",
    seatNo: 1,
    seatLabel: "S-01",
    status: "occupied",
    activeAssignmentCount: 1,
    studentId: "stu_existing",
    isActive: true,
  });
  store.seed("users/owner_inv/libraries/default_library/seats/room_a_2", {
    id: "room_a_2",
    roomId: "room_a",
    roomName: "Main Hall",
    seatNo: 2,
    seatLabel: "S-02",
    status: "empty",
    activeAssignmentCount: 0,
    studentId: "",
    isActive: true,
  });
  store.seed("users/owner_inv/libraries/default_library/seat_assignments/shift_morn__room_a_1", {
    assignmentId: "shift_morn__room_a_1",
    seatId: "room_a_1",
    shiftId: "shift_morn",
    startMinutes: 360,
    endMinutes: 720,
    crossesMidnight: false,
    isActive: true,
  });
  store.seed("users/owner_inv/libraries/default_library/seat_schedules/room_a_1", {
    seatId: "room_a_1",
    activeAssignments: {
      shift_morn__room_a_1: {
        assignmentId: "shift_morn__room_a_1",
        studentId: "stu_existing",
        shiftId: "shift_morn",
        startMinutes: 360,
        endMinutes: 720,
      },
    },
  });
  store.seed("users/owner_inv/libraries/default_library/dashboard_stats/current", {
    totalSeats: 2,
    availableSeats: 1,
  });
  store.seed("student_profiles/stu_auth_9", {
    uid: "stu_auth_9",
    globalStudentCode: "SNH-0009",
    email: "anita@student.test",
    displayName: "Anita Sharma",
    phone: "9876501234",
  });

  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    now: () => nowMs,
  });
  let uploadedArgs = null;
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => nowMs,
    uploadPhoto: async (args) => {
      uploadedArgs = args;
      return `https://firebasestorage.googleapis.com/v0/b/my123-99994.firebasestorage.app/o/student_join_photos%2F${args.studentUid}%2F${args.requestId}.jpg?alt=media&token=tok1`;
    },
  });

  // 1. Owner getSetup automatically loads shifts (with exact defaultMonthlyFee) & rooms
  const setup = await manageDir({
    auth: {uid: "owner_inv", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(setup.shiftOptions.length, 2);
  const mornOpt = setup.shiftOptions.find((s) => s.id === "shift_morn");
  const eveOpt = setup.shiftOptions.find((s) => s.id === "shift_eve");
  assert.equal(mornOpt.monthlyFee, 700);
  assert.equal(eveOpt.monthlyFee, 550);
  assert.equal(setup.roomOptions.length, 1);
  assert.equal(setup.roomOptions[0].roomName, "Main Hall");
  assert.equal(setup.roomOptions[0].seatCountForShifts.shift_morn, 1);
  assert.equal(setup.roomOptions[0].seatCountForShifts.shift_eve, 2);

  // 2. Owner saves listing with shareShifts=true, shareRooms=false first -> details hides rooms
  await manageDir({
    auth: {uid: "owner_inv", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      shareShifts: true,
      shareRooms: false,
      name: "Suneha Study Hub",
      city: "Jaipur",
    },
  });
  const publicId = derivePublicLibraryId("owner_inv");
  const detailsHiddenRooms = await studentDir({
    auth: null,
    data: {action: "getLibraryDetails", publicLibraryId: publicId},
  });
  assert.equal(detailsHiddenRooms.library.shareRooms, false);
  assert.equal(detailsHiddenRooms.library.roomOptions.length, 0);
  assert.equal(detailsHiddenRooms.library.vacantSeats.length, 0);
  assert.equal(detailsHiddenRooms.library.shiftOptions.length, 2);

  // 3. Owner toggles shareRooms=true -> Student sees S-01 available in Evening but NOT Morning!
  await manageDir({
    auth: {uid: "owner_inv", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      shareShifts: true,
      shareRooms: true,
      name: "Suneha Study Hub",
      city: "Jaipur",
    },
  });
  const detailsOpen = await studentDir({
    auth: null,
    data: {action: "getLibraryDetails", publicLibraryId: publicId},
  });
  assert.equal(detailsOpen.library.shareRooms, true);
  assert.equal(detailsOpen.library.vacantSeats.length, 2);
  const s1 = detailsOpen.library.vacantSeats.find((v) => v.seatDocId === "room_a_1");
  const s2 = detailsOpen.library.vacantSeats.find((v) => v.seatDocId === "room_a_2");
  assert.deepEqual(s1.availableShiftIds, ["shift_eve"]);
  assert.deepEqual(s2.availableShiftIds, ["shift_eve", "shift_morn"]);

  // 4. Booking conflicted Morning seat S-01 fails cleanly
  await assert.rejects(
      studentDir({
        auth: {uid: "stu_auth_9", token: {role: "student"}},
        data: {
          action: "submitJoinRequest",
          publicLibraryId: publicId,
          studentName: "Anita Sharma",
          studentPhone: "9876501234",
          requestedShiftId: "shift_morn",
          requestedSeatDocId: "room_a_1",
        },
      }),
      {code: "failed-precondition"},
  );

  // 5. Booking S-01 in Evening WITH compressed photo succeeds and server sets fee=550
  const reqRes = await studentDir({
    auth: {uid: "stu_auth_9", token: {role: "student"}},
    data: {
      action: "submitJoinRequest",
      publicLibraryId: publicId,
      studentName: "Anita Sharma",
      studentPhone: "9876501234",
      fatherName: "Rajesh Sharma",
      address: "Vaishali Nagar",
      gender: "Female",
      requestedShiftId: "shift_eve",
      requestedRoomId: "room_a",
      requestedSeatDocId: "room_a_1",
      studentPhotoBase64: "ZmFrZWpwZWc=",
    },
  });
  assert.equal(uploadedArgs.studentUid, "stu_auth_9");
  assert.equal(reqRes.request.requestedFee, 550);
  assert.equal(reqRes.request.requestedSeatNumber, "S-01");
  assert.equal(reqRes.request.requestedRoomName, "Main Hall");
  assert.ok(reqRes.request.studentPhotoUrl.includes("student_join_photos"));

  const ownerReqs = await manageDir({
    auth: {uid: "owner_inv", token: {}},
    data: {action: "listJoinRequests"},
  });
  assert.equal(ownerReqs.requests.length, 1);
  assert.equal(ownerReqs.requests[0].requestedFee, 550);
  assert.equal(ownerReqs.requests[0].fatherName, "Rajesh Sharma");
  assert.ok(ownerReqs.requests[0].studentPhotoUrl.includes("student_join_photos"));

  // Approving request copies photoUrl to student doc if student doc didn't have one
  store.seed("users/owner_inv/libraries/default_library/students/stu_9", {
    studentCode: "STD-0009",
    studentName: "Anita Sharma",
    roomName: "Main Hall",
    seatId: "S-01",
    shiftName: "Evening",
    feeAmount: 550,
    totalPaid: 0,
    pendingFee: 550,
    validityDays: 30,
  });
  await manageDir({
    auth: {uid: "owner_inv", token: {}},
    data: {
      action: "approveJoinRequest",
      requestId: ownerReqs.requests[0].id,
      studentId: "stu_9",
    },
  });
  const savedStu = store.read("users/owner_inv/libraries/default_library/students/stu_9");
  assert.equal(savedStu.photoUrl, ownerReqs.requests[0].studentPhotoUrl);
});

test("enforces single-phone device lock against proxy logins and supports owner device reset", async () => {
  const nowMs = Date.UTC(2026, 11, 7, 4, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  seedActiveOwnerLibrary(store, "owner_dev", nowMs);

  store.seed("student_profiles/stu_auth_dev", {
    studentUid: "stu_auth_dev",
    globalStudentCode: "SNH-0010",
    email: "dev@student.test",
    displayName: "Amit Kumar",
    role: "student",
    linkedLibraryOwnerUid: "owner_dev",
    linkedLibraryStudentDocId: "stu_1",
  });
  store.seed("users/owner_dev/libraries/default_library/student_app_links/stu_1", {
    studentAuthUid: "stu_auth_dev",
    globalStudentCode: "SNH-0010",
    studentEmail: "dev@student.test",
  });

  const scanQr = createScanLibraryAttendanceQrHandler({
    firestore: store,
    now: () => nowMs,
  });
  const getDashboard = createGetStudentLibraryDashboardHandler({
    firestore: store,
    now: () => nowMs,
  });
  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    assertNotBlocked: async () => {},
    now: () => nowMs,
  });

  const qrPayload =
    "suneha://attendance?lib=owner_dev&lid=default_library&v=1&k=SecretKey987654&m=printed_simple";

  // 0. Missing deviceId rejected when single-phone lock is enabled (default)
  await assert.rejects(
      scanQr({
        auth: {uid: "stu_auth_dev", token: {role: "student"}},
        data: {qrData: qrPayload},
      }),
      {code: "failed-precondition"},
  );

  // 1. First valid phone binds automatically on first QR scan
  const firstScan = await scanQr({
    auth: {uid: "stu_auth_dev", token: {role: "student"}},
    data: {
      qrData: qrPayload,
      deviceId: "android_primary_phone_9988aabb",
      deviceLabel: "Vivo V29",
    },
  });
  assert.equal(firstScan.action, "checked_in");

  const dashSame = await getDashboard({
    auth: {uid: "stu_auth_dev", token: {role: "student"}},
    data: {deviceId: "android_primary_phone_9988aabb"},
  });
  assert.equal(dashSame.scanPolicy.requireSingleDeviceLock, true);
  assert.equal(dashSame.scanPolicy.deviceBound, true);
  assert.equal(dashSame.scanPolicy.isCurrentDeviceAuthorized, true);
  assert.ok(dashSame.scanPolicy.boundDeviceLabel.includes("Vivo V29"));

  // 2. Friend logs into same student account on a different phone -> dashboard flags + scan blocked!
  const dashProxy = await getDashboard({
    auth: {uid: "stu_auth_dev", token: {role: "student"}},
    data: {deviceId: "android_friend_phone_1122ccdd"},
  });
  assert.equal(dashProxy.scanPolicy.isCurrentDeviceAuthorized, false);

  await assert.rejects(
      scanQr({
        auth: {uid: "stu_auth_dev", token: {role: "student"}},
        data: {
          qrData: qrPayload,
          deviceId: "android_friend_phone_1122ccdd",
          deviceLabel: "Oppo Reno",
        },
      }),
      {code: "permission-denied"},
  );

  // 3. Owner resets bound device -> student's new phone binds on next scan!
  const resetRes = await manageDir({
    auth: {uid: "owner_dev", token: {}},
    data: {action: "resetStudentDevice", studentId: "stu_1"},
  });
  assert.equal(resetRes.reset, true);

  const dashAfterReset = await getDashboard({
    auth: {uid: "stu_auth_dev", token: {role: "student"}},
    data: {deviceId: "android_new_phone_5566eeff"},
  });
  assert.equal(dashAfterReset.scanPolicy.deviceBound, false);
  assert.equal(dashAfterReset.scanPolicy.isCurrentDeviceAuthorized, true);
});

test("submitSeatClaimRequest verifies server-only matches without leaking data, auto-binds device on approval, and rate-limits spam", async () => {
  const nowMs = Date.UTC(2026, 11, 7, 8, 0, 0);
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  seedActiveOwnerLibrary(store, "owner_claim", nowMs);
  store.seed("users/owner_claim/libraries/default_library/students/stu_1", {
    studentCode: "STD-0001",
    studentName: "Rahul Kumar",
    phoneNumber: "9876543210",
    roomName: "Hall A",
    seatId: "A-04",
    shiftName: "Morning",
    isDeleted: false,
  });

  store.seed("student_profiles/claim_stu_1", {
    studentUid: "claim_stu_1",
    globalStudentCode: "SNH-0050",
    email: "claim1@student.test",
    displayName: "Rahul Kumar",
    role: "student",
  });
  store.seed("student_profiles/claim_stu_spam", {
    studentUid: "claim_stu_spam",
    globalStudentCode: "SNH-0051",
    email: "spam@student.test",
    displayName: "Spam Tester",
    role: "student",
  });

  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    assertNotBlocked: async () => {},
    now: () => nowMs,
  });
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => nowMs,
  });
  const scanQr = createScanLibraryAttendanceQrHandler({
    firestore: store,
    now: () => nowMs,
  });

  await manageDir({
    auth: {uid: "owner_claim", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Claim Hub",
      city: "Jaipur",
    },
  });
  const publicId = derivePublicLibraryId("owner_claim");

  // Untrusted external photo URL rejected on submitJoinRequest
  await assert.rejects(
      studentDir({
        auth: {uid: "claim_stu_1", token: {role: "student"}},
        data: {
          action: "submitJoinRequest",
          publicLibraryId: publicId,
          studentName: "Rahul Kumar",
          studentPhone: "9876543210",
          studentPhotoUrl: "https://evil.example.com/payload.jpg",
        },
      }),
      {code: "invalid-argument"},
  );

  // Student submits seat claim with Seat A-4 (matching A-04!) + phone + Student ID + deviceId
  const claimRes = await studentDir({
    auth: {uid: "claim_stu_1", token: {role: "student"}},
    data: {
      action: "submitSeatClaimRequest",
      publicLibraryId: publicId,
      studentName: "Rahul Kumar",
      claimedSeatNumber: "A-4",
      claimedStudentCode: "std-0001",
      studentPhone: "+91 9876543210",
      deviceId: "android_claim_primary_7788",
      deviceLabel: "OnePlus 12R",
    },
  });
  assert.equal(claimRes.request.requestType, "seat_claim");
  assert.equal(claimRes.request.claimedStudentCode, "STD-0001");
  assert.equal(claimRes.request.claimedSeatNumber, "A-4");
  assert.equal(claimRes.request.matchedStudentDocId, undefined);
  assert.equal(claimRes.request.matchedPhoneHint, undefined);

  // Stored doc and student listMyJoinRequests NEVER leak owner match metadata or raw device hash
  const storedDoc = store.read(`library_join_requests/${claimRes.request.id}`);
  assert.equal(storedDoc.matchedStudentDocId, undefined);
  const myReqs = await studentDir({
    auth: {uid: "claim_stu_1", token: {role: "student"}},
    data: {action: "listMyJoinRequests"},
  });
  assert.equal(myReqs.requests.length, 1);
  assert.equal(myReqs.requests[0].claimMatchLevel, undefined);
  assert.equal(myReqs.requests[0].requestDeviceIdHash, undefined);

  // Owner listJoinRequests computes live exact match server-side
  const ownerList = await manageDir({
    auth: {uid: "owner_claim", token: {}},
    data: {action: "listJoinRequests"},
  });
  assert.equal(ownerList.requests.length, 1);
  const item = ownerList.requests[0];
  assert.equal(item.requestType, "seat_claim");
  assert.equal(item.claimMatchLevel, "exact");
  assert.equal(item.matchedStudentDocId, "stu_1");
  assert.equal(item.matchedStudentCode, "STD-0001");
  assert.equal(item.matchedPhoneHint, "••••3210");

  // Owner 1-tap approves using matchedStudentDocId -> auto-binds student's claiming phone!
  const approved = await manageDir({
    auth: {uid: "owner_claim", token: {}},
    data: {
      action: "approveJoinRequest",
      requestId: item.id,
      studentId: item.matchedStudentDocId,
    },
  });
  assert.equal(approved.approved, true);
  assert.equal(approved.studentId, "stu_1");

  const qrPayload =
    "suneha://attendance?lib=owner_claim&lid=default_library&v=1&k=SecretKey987654&m=printed_simple";
  // Different phone immediately blocked because claiming phone was auto-bound!
  await assert.rejects(
      scanQr({
        auth: {uid: "claim_stu_1", token: {role: "student"}},
        data: {
          qrData: qrPayload,
          deviceId: "android_intruder_phone_0000",
        },
      }),
      {code: "permission-denied"},
  );
  // Same claiming phone succeeds!
  const scanOk = await scanQr({
    auth: {uid: "claim_stu_1", token: {role: "student"}},
    data: {
      qrData: qrPayload,
      deviceId: "android_claim_primary_7788",
      deviceLabel: "OnePlus 12R",
    },
  });
  assert.equal(scanOk.action, "checked_in");

  // Rate limit blocks >8 seat claim attempts within 15 minutes
  for (let i = 0; i < 8; i++) {
    await assert.rejects(
        studentDir({
          auth: {uid: "claim_stu_spam", token: {role: "student"}},
          data: {
            action: "submitSeatClaimRequest",
            publicLibraryId: "lib_nonexistent_test",
            studentName: "Spam Tester",
            claimedSeatNumber: `S-${i + 1}`,
            studentPhone: "9876500000",
          },
        }),
        {code: "not-found"},
    );
  }
  await assert.rejects(
      studentDir({
        auth: {uid: "claim_stu_spam", token: {role: "student"}},
        data: {
          action: "submitSeatClaimRequest",
          publicLibraryId: "lib_nonexistent_test",
          studentName: "Spam Tester",
          claimedSeatNumber: "S-9",
          studentPhone: "9876500000",
        },
      }),
      {code: "resource-exhausted"},
  );
});

test("optional library photos upload, validate securely, and appear in directory setup, search, and details", async () => {
  const store = wrapStoreWithQueries(new MemoryStore());
  const auth = makeAuthDouble();
  const nowMs = Date.UTC(2026, 5, 10, 9, 0, 0);

  seedActiveOwnerLibrary(store, "owner_photo", nowMs);
  store.seed("users/owner_photo/profile/main", {
    libraryName: "Suneha Visual Hub",
    username: "SVH01",
  });

  const manageDirDefault = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    assertNotBlocked: async () => {},
    now: () => nowMs,
  });

  // 1) Real default validator rejects invalid magic bytes and oversized payloads
  await assert.rejects(
      manageDirDefault({
        auth: {uid: "owner_photo", token: {}},
        data: {
          action: "uploadLibraryPhoto",
          photoBase64: Buffer.from("not-an-image").toString("base64"),
        },
      }),
      {code: "invalid-argument"},
  );

  const oversizedJpeg = Buffer.alloc(390 * 1024, 0xaa);
  oversizedJpeg[0] = 0xff;
  oversizedJpeg[1] = 0xd8;
  await assert.rejects(
      manageDirDefault({
        auth: {uid: "owner_photo", token: {}},
        data: {
          action: "uploadLibraryPhoto",
          photoBase64: oversizedJpeg.toString("base64"),
        },
      }),
      {code: "invalid-argument"},
  );

  // Student account cannot upload library photos
  await assert.rejects(
      manageDirDefault({
        auth: {uid: "stu_forbidden", token: {role: "student"}},
        data: {
          action: "uploadLibraryPhoto",
          photoBase64: "dGVzdA==",
        },
      }),
      {code: "permission-denied"},
  );

  let uploadSeq = 0;
  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: auth,
    assertNotBlocked: async () => {},
    uploadLibraryPhoto: async ({ownerUid, photoId}) => {
      uploadSeq += 1;
      return `https://firebasestorage.googleapis.com/v0/b/my123-99994.firebasestorage.app/o/${encodeURIComponent(`library_listing_photos/${ownerUid}/${uploadSeq}_${photoId}.jpg`)}?alt=media&token=tok${uploadSeq}`;
    },
    now: () => nowMs,
  });
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => nowMs,
  });
  const publicId = derivePublicLibraryId("owner_photo");

  // 2) Optional photos start empty before any upload
  await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Visual Hub",
      city: "Patna",
    },
  });
  const initialSetup = await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(initialSetup.coverPhotoUrl, "");
  assert.deepEqual(initialSetup.photoUrls, []);

  // 3) Upload 2 optional photos, reject untrusted URL, save with 2nd photo promoted to cover
  const validJpegB64 = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]).toString("base64");
  const up1 = await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {action: "uploadLibraryPhoto", photoBase64: validJpegB64},
  });
  const up2 = await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {action: "uploadLibraryPhoto", photoBase64: validJpegB64},
  });
  assert.ok(up1.photoUrl.startsWith("https://firebasestorage.googleapis.com/"));
  assert.ok(up2.photoUrl.startsWith("https://firebasestorage.googleapis.com/"));

  await assert.rejects(
      manageDir({
        auth: {uid: "owner_photo", token: {}},
        data: {
          action: "saveListing",
          isPublished: true,
          name: "Suneha Visual Hub",
          city: "Patna",
          photoUrls: ["https://evil.example.com/spoof.jpg"],
        },
      }),
      {code: "invalid-argument"},
  );

  await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Visual Hub",
      city: "Patna",
      coverPhotoUrl: up2.photoUrl,
      photoUrls: [up1.photoUrl, up2.photoUrl],
    },
  });

  const savedSetup = await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(savedSetup.coverPhotoUrl, up2.photoUrl);
  assert.deepEqual(savedSetup.photoUrls, [up2.photoUrl, up1.photoUrl]);

  const searchRes = await studentDir({
    auth: null,
    data: {action: "searchLibraries", query: "Visual Hub"},
  });
  assert.equal(searchRes.libraries.length, 1);
  assert.equal(searchRes.libraries[0].coverPhotoUrl, up2.photoUrl);
  assert.deepEqual(searchRes.libraries[0].photoUrls, [up2.photoUrl, up1.photoUrl]);

  const detailsRes = await studentDir({
    auth: null,
    data: {action: "getLibraryDetails", publicLibraryId: publicId},
  });
  assert.equal(detailsRes.library.coverPhotoUrl, up2.photoUrl);
  assert.deepEqual(detailsRes.library.photoUrls, [up2.photoUrl, up1.photoUrl]);

  // 4) Owner can clear optional photos back to empty
  await manageDir({
    auth: {uid: "owner_photo", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Visual Hub",
      city: "Patna",
      coverPhotoUrl: "",
      photoUrls: [],
    },
  });
  const clearedDetails = await studentDir({
    auth: null,
    data: {action: "getLibraryDetails", publicLibraryId: publicId},
  });
  assert.equal(clearedDetails.library.coverPhotoUrl, "");
  assert.deepEqual(clearedDetails.library.photoUrls, []);
});

test("Library ID defaults cleanly, can be customized uniquely from Edit Profile or Student App, and syncs everywhere without changing owner login username", async () => {
  const store = wrapStoreWithQueries(new MemoryStore());
  const nowMs = Date.UTC(2026, 11, 8, 12, 0, 0);
  const authDouble = makeAuthDouble();

  // Owner 1 & Owner 2 with auto-generated login usernames
  seedActiveOwnerLibrary(store, "owner_1", nowMs);
  store.seed("login_index/sun00001", {ownerUid: "owner_1", username: "SUN00001"});
  store.seed("users/owner_2", {uid: "owner_2", status: "active", username: "SUN00002"});
  store.seed("users/owner_2/profile/main", {username: "SUN00002", libraryName: "Beta Hall"});
  store.seed("login_index/sun00002", {ownerUid: "owner_2", username: "SUN00002"});

  // Existing linked student under Owner 1
  store.seed("student_profiles/stu_auth_1", {
    studentUid: "stu_auth_1",
    linkedLibraryOwnerUid: "owner_1",
    linkedLibraryCode: "SUN00001",
    linkedLibraryName: "Suneha Study Hub",
  });
  store.seed("users/owner_1/libraries/default_library/student_app_links/stu_1", {
    studentAuthUid: "stu_auth_1",
  });
  store.seed("users/owner_1/libraries/default_library/students/stu_2", {
    studentCode: "STD-0002",
    studentName: "Priya Verma",
  });

  const manageDir = createManageStudentAppDirectoryHandler({
    firestore: store,
    firebaseAuth: authDouble,
    now: () => nowMs,
  });
  const studentDir = createStudentLibraryDirectoryHandler({
    firestore: store,
    now: () => nowMs,
  });
  const updateProfile = createUpdateOwnerLibraryProfileHandler({
    firestore: store,
    firebaseAuth: authDouble,
  });
  const createCode = createCreateStudentLinkCodeHandler({
    firestore: store,
    assertNotBlocked: async () => {},
    now: () => nowMs,
  });

  // 1) Publish initially uses auto-generated username as Library ID
  await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Study Hub",
      city: "Fatehabad",
    },
  });
  let setup = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(setup.libraryCode, "SUN00001");

  // 2) Cannot hijack another owner's auto-generated login_index username
  await assert.rejects(
      () => updateProfile({
        auth: {uid: "owner_1", token: {}},
        data: {
          ownerName: "Neha Sharma",
          libraryName: "Suneha Prime Hub",
          libraryCode: "SUN00002",
          town: "Hisar",
          district: "Hisar",
          state: "Haryana",
          country: "India",
        },
      }),
      {code: "already-exists"},
  );

  // 3) Invalid/reserved Library IDs rejected cleanly
  await assert.rejects(
      () => updateProfile({
        auth: {uid: "owner_1", token: {}},
        data: {
          ownerName: "Neha Sharma",
          libraryName: "Suneha Prime Hub",
          libraryCode: "default_library",
        },
      }),
      {code: "invalid-argument"},
  );

  // 4) Customize Library ID + profile details from Edit Library Profile
  const profRes = await updateProfile({
    auth: {uid: "owner_1", token: {}},
    data: {
      ownerName: "Neha Sharma",
      libraryName: "Suneha Prime Hub",
      libraryCode: "NKSUNEHA",
      town: "Hisar",
      district: "Hisar",
      state: "Haryana",
      country: "India",
    },
  });
  assert.equal(profRes.libraryCode, "NKSUNEHA");
  assert.equal(profRes.libraryName, "Suneha Prime Hub");

  // Owner login username & login_index stay completely untouched
  assert.equal(store.read("users/owner_1/profile/main").username, "SUN00001");
  assert.equal(store.read("login_index/sun00001").ownerUid, "owner_1");
  // Public directory, Student App config, index, and linked student profile updated
  setup = await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {action: "getSetup"},
  });
  assert.equal(setup.libraryCode, "NKSUNEHA");
  assert.equal(setup.name, "Suneha Prime Hub");
  assert.equal(setup.city, "Hisar");
  assert.equal(store.read("student_profiles/stu_auth_1").linkedLibraryCode, "NKSUNEHA");
  assert.equal(store.read("student_profiles/stu_auth_1").linkedLibraryName, "Suneha Prime Hub");
  assert.equal(store.read("library_code_index/sun00001"), undefined);
  assert.equal(store.read("library_code_index/nksuneha").ownerUid, "owner_1");

  // 5) Student search finds library by new Library ID and link code uses it
  const searchByNewId = await studentDir({
    auth: null,
    data: {action: "searchLibraries", query: "NKSUNEHA"},
  });
  assert.equal(searchByNewId.libraries.length, 1);
  assert.equal(searchByNewId.libraries[0].libraryCode, "NKSUNEHA");

  const linkRes = await createCode({
    auth: {uid: "owner_1", token: {}},
    data: {studentId: "stu_2"},
  });
  assert.equal(store.read(`student_link_codes/${linkRes.code}`).libraryCode, "NKSUNEHA");

  // 6) Updating Library ID from Set Student App also checks uniqueness and updates index
  await assert.rejects(
      () => manageDir({
        auth: {uid: "owner_1", token: {}},
        data: {
          action: "saveListing",
          isPublished: true,
          name: "Suneha Prime Hub",
          city: "Hisar",
          libraryCode: "SUN00002",
        },
      }),
      {code: "already-exists"},
  );

  await manageDir({
    auth: {uid: "owner_1", token: {}},
    data: {
      action: "saveListing",
      isPublished: true,
      name: "Suneha Prime Hub",
      city: "Hisar",
      libraryCode: "PRIME-01",
    },
  });
  assert.equal(store.read("library_code_index/nksuneha"), undefined);
  assert.equal(store.read("library_code_index/prime-01").ownerUid, "owner_1");
  assert.equal(store.read("users/owner_1/libraries/default_library").libraryCode, "PRIME-01");
  assert.equal(store.read("student_profiles/stu_auth_1").linkedLibraryCode, "PRIME-01");

  // 7) Legacy owner whose login_index doc only has uid (without ownerUid) can edit library name smoothly
  store.seed("users/owner_legacy", {uid: "owner_legacy", status: "active", username: "nksuneha"});
  store.seed("users/owner_legacy/profile/main", {username: "nksuneha", libraryName: "Suneha Library"});
  store.seed("users/owner_legacy/libraries/default_library", {libraryName: "Suneha Library"});
  store.seed("login_index/nksuneha", {uid: "owner_legacy", username: "nksuneha"});
  const legacySave = await updateProfile({
    auth: {uid: "owner_legacy", token: {}},
    data: {
      ownerName: "NK Suneha",
      libraryName: "Suneha",
      town: "Sanchla",
      district: "Fatehabad",
      state: "Haryana",
      country: "India",
    },
  });
  assert.equal(legacySave.libraryName, "Suneha");
  assert.equal(legacySave.libraryCode, "nksuneha");
  assert.equal(store.read("library_code_index/nksuneha").ownerUid, "owner_legacy");
});
