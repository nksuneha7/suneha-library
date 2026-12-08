/* eslint-disable require-jsdoc, max-len */
"use strict";

const crypto = require("crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");
const {HttpsError, onCall} = require("firebase-functions/v2/https");

const {assertOwnerNotBlocked} = require("./owner_account_guard");
const {
  assertNotStudentAccountClaims,
  assertNotStudentProfileDocument,
} = require("./student_account_guard");

if (getApps().length === 0) {
  initializeApp();
}

const DEFAULT_LIBRARY_ID = "default_library";
const IST_OFFSET_MS = (5 * 60 + 30) * 60 * 1000;
const LINK_CODE_TTL_MS = 15 * 60 * 1000;
const RATE_LIMIT_WINDOW_MS = 15 * 60 * 1000;
const RATE_LIMIT_MAX_ATTEMPTS = 8;

function cleanText(value) {
  return typeof value === "string" ? value.trim() : "";
}

function hashStudentDeviceId(rawDeviceId) {
  const cleaned = cleanText(rawDeviceId);
  if (cleaned.length < 12 || cleaned.length > 128) return "";
  return crypto
      .createHash("sha256")
      .update(`suneha-student-device-v1:${cleaned}`)
      .digest("hex");
}

function formatStudentDeviceLabel(rawLabel, rawDeviceId) {
  const cleanedId = cleanText(rawDeviceId);
  const alnum = cleanedId.replace(/[^a-zA-Z0-9]/g, "");
  const tail4 = alnum.length >= 4 ? alnum.slice(-4).toUpperCase() : "";
  const label = cleanText(rawLabel).slice(0, 40) || "Android Phone";
  return tail4 ? `${label} (••••${tail4})` : label;
}

async function consumeStudentRateLimit({
  firestore,
  collection,
  key,
  nowMs,
  limitMessage,
}) {
  const limitRef = firestore.collection(collection).doc(key);
  await firestore.runTransaction(async (transaction) => {
    const snap = await transaction.get(limitRef);
    const data = snap.exists ? snap.data() || {} : {};
    const windowStartMs = toUtcMillis(data.windowStartAt) || 0;
    const withinWindow =
      windowStartMs > 0 && nowMs - windowStartMs < RATE_LIMIT_WINDOW_MS;
    const attempts = withinWindow ? Math.max(0, readInt(data.attempts, 0)) : 0;

    if (attempts >= RATE_LIMIT_MAX_ATTEMPTS) {
      throw new HttpsError(
          "resource-exhausted",
          limitMessage || "Too many attempts. Please wait 15 minutes and try again.",
      );
    }

    const nextWindowStart = withinWindow ?
      Timestamp.fromMillis(windowStartMs) :
      Timestamp.fromMillis(nowMs);
    transaction.set(
        limitRef,
        {
          attempts: attempts + 1,
          windowStartAt: nextWindowStart,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {merge: true},
    );
  });
}

function firstDefined(...values) {
  for (const v of values) {
    if (v !== undefined && v !== null) return v;
  }
  return undefined;
}

function readInt(value, fallback = 0) {
  if (Number.isInteger(value)) return value;
  if (typeof value === "number" && Number.isFinite(value)) {
    return Math.trunc(value);
  }
  const safe = value === undefined || value === null ? "" : value;
  const parsed = Number.parseInt(String(safe).trim(), 10);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function readFiniteNumber(value, fallback = 0) {
  if (typeof value === "number" && Number.isFinite(value)) return value;
  const safe = value === undefined || value === null ? "" : value;
  const parsed = Number.parseFloat(String(safe).trim());
  return Number.isFinite(parsed) ? parsed : fallback;
}

function toUtcMillis(value) {
  if (!value) return null;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (typeof value === "object") {
    if (typeof value._seconds === "number") {
      return (
        value._seconds * 1000 +
        Math.floor(readFiniteNumber(value._nanoseconds, 0) / 1e6)
      );
    }
    if (typeof value.seconds === "number") {
      return (
        value.seconds * 1000 +
        Math.floor(readFiniteNumber(value.nanoseconds, 0) / 1e6)
      );
    }
  }
  if (value instanceof Date) return value.getTime();
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "string") {
    const parsed = Date.parse(value.trim());
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

function istKeysFromMillis(utcMillis) {
  const ist = new Date(utcMillis + IST_OFFSET_MS);
  const year = ist.getUTCFullYear();
  const month = String(ist.getUTCMonth() + 1).padStart(2, "0");
  const day = String(ist.getUTCDate()).padStart(2, "0");
  const dateKey = `${year}-${month}-${day}`;
  const monthKey = `${year}-${month}`;
  return {dateKey, monthKey};
}

function normalizeShiftKey(rawShiftId) {
  const trimmed = cleanText(rawShiftId).toLowerCase();
  if (!trimmed) return "default";
  const sanitized = trimmed
      .replace(/[^a-z0-9_-]+/g, "_")
      .replace(/_+/g, "_")
      .replace(/^_+|_+$/g, "");
  if (!sanitized) return "default";
  return sanitized.length > 64 ? sanitized.slice(0, 64) : sanitized;
}

function buildRecordId({dateKey, shiftKey, studentId}) {
  return `${dateKey}__${normalizeShiftKey(shiftKey)}__${studentId}`;
}

function isSubscriptionActiveAt(subData, nowMs) {
  if (!subData || typeof subData !== "object") return false;
  const status = cleanText(subData.status).toLowerCase();
  if (status !== "active" && status !== "trial") return false;
  const endMs = toUtcMillis(subData.endDate);
  return endMs !== null && endMs > nowMs;
}

function parseDeskQrPayload(rawQr) {
  const raw = cleanText(rawQr);
  if (!raw) return null;
  try {
    const parsed = new URL(raw);
    if (parsed.protocol !== "suneha:" || parsed.hostname !== "attendance") {
      return null;
    }
    const lib = cleanText(parsed.searchParams.get("lib"));
    const lid = cleanText(parsed.searchParams.get("lid")) || DEFAULT_LIBRARY_ID;
    const version = readInt(parsed.searchParams.get("v"), 0);
    const key = cleanText(parsed.searchParams.get("k"));
    const mode = cleanText(parsed.searchParams.get("m")) || "printed_simple";
    if (!lib || version < 1 || key.length < 8) return null;
    return {lib, lid, version, key, mode};
  } catch (error) {
    return null;
  }
}

function haversineDistanceMeters(lat1, lng1, lat2, lng2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const earthRadiusM = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return earthRadiusM * c;
}

function emptySummary({ownerUid, libraryId, dateKey, monthKey}) {
  return {
    ownerUid,
    libraryId,
    dateKey,
    monthKey,
    presentCount: 0,
    absentCount: 0,
    lateCount: 0,
    leaveCount: 0,
    insideCount: 0,
    checkedOutCount: 0,
    markedCount: 0,
    byShift: {},
  };
}

function cloneSummary(raw, {ownerUid, libraryId, dateKey, monthKey}) {
  const base = emptySummary({ownerUid, libraryId, dateKey, monthKey});
  if (!raw || typeof raw !== "object") return base;
  const byShift = {};
  if (raw.byShift && typeof raw.byShift === "object") {
    for (const [k, v] of Object.entries(raw.byShift)) {
      if (v && typeof v === "object") {
        const cleanBucket = {};
        for (const [sk, sv] of Object.entries(v)) {
          const val = Math.max(0, readInt(sv, 0));
          if (val > 0) cleanBucket[sk] = val;
        }
        if (Object.keys(cleanBucket).length > 0) byShift[k] = cleanBucket;
      }
    }
  }
  return {
    ownerUid: cleanText(raw.ownerUid) || ownerUid,
    libraryId: cleanText(raw.libraryId) || libraryId,
    dateKey: cleanText(raw.dateKey) || dateKey,
    monthKey: cleanText(raw.monthKey) || monthKey,
    presentCount: Math.max(0, readInt(raw.presentCount, 0)),
    absentCount: Math.max(0, readInt(raw.absentCount, 0)),
    lateCount: Math.max(0, readInt(raw.lateCount, 0)),
    leaveCount: Math.max(0, readInt(raw.leaveCount, 0)),
    insideCount: Math.max(0, readInt(raw.insideCount, 0)),
    checkedOutCount: Math.max(0, readInt(raw.checkedOutCount, 0)),
    markedCount: Math.max(0, readInt(raw.markedCount, 0)),
    byShift,
  };
}

function applySummaryTransition(summary, previousRecord, nextRecord) {
  const next = structuredClone(summary);
  const adjust = (rec, delta) => {
    if (!rec) return;
    const status = cleanText(rec.status).toLowerCase();
    if (status === "present") {
      next.presentCount = Math.max(0, next.presentCount + delta);
    } else if (status === "absent") {
      next.absentCount = Math.max(0, next.absentCount + delta);
    } else if (status === "late") {
      next.lateCount = Math.max(0, next.lateCount + delta);
    } else if (status === "leave") {
      next.leaveCount = Math.max(0, next.leaveCount + delta);
    }
    const checkState = cleanText(rec.checkState).toLowerCase();
    if (checkState === "inside") {
      next.insideCount = Math.max(0, next.insideCount + delta);
    } else if (checkState === "checked_out") {
      next.checkedOutCount = Math.max(0, next.checkedOutCount + delta);
    }
    next.markedCount = Math.max(0, next.markedCount + delta);

    const sKey = normalizeShiftKey(rec.shiftKey || rec.shiftId || "default");
    if (!next.byShift[sKey]) next.byShift[sKey] = {};
    const val = Math.max(0, (next.byShift[sKey][status] || 0) + delta);
    if (val === 0) {
      delete next.byShift[sKey][status];
    } else {
      next.byShift[sKey][status] = val;
    }
    if (Object.keys(next.byShift[sKey]).length === 0) {
      delete next.byShift[sKey];
    }
  };

  if (previousRecord) adjust(previousRecord, -1);
  if (nextRecord) adjust(nextRecord, 1);
  return next;
}

async function assertVerifiedStudentCaller({firestore, request}) {
  const studentUid = cleanText(request && request.auth && request.auth.uid);
  if (!studentUid) {
    throw new HttpsError("unauthenticated", "Please sign in to continue.");
  }
  const role = cleanText(
      request.auth && request.auth.token && request.auth.token.role,
  ).toLowerCase();
  if (role === "owner" || role === "super_admin") {
    throw new HttpsError(
        "permission-denied",
        "Owner or Admin accounts cannot perform student actions.",
    );
  }
  const profileRef = firestore.doc(`student_profiles/${studentUid}`);
  const [ownerSnap, adminSnap, profileSnap] = await Promise.all([
    firestore.doc(`users/${studentUid}`).get(),
    firestore.doc(`super_admins/${studentUid}`).get(),
    profileRef.get(),
  ]);
  if (ownerSnap.exists || adminSnap.exists) {
    throw new HttpsError(
        "permission-denied",
        "Owner or Admin accounts cannot perform student actions.",
    );
  }
  if (!profileSnap.exists) {
    throw new HttpsError(
        "failed-precondition",
        "Please connect your Google Student account first.",
    );
  }
  return {
    studentUid,
    profileRef,
    profileData: profileSnap.data() || {},
  };
}

function serializeAttendanceRecord(id, data) {
  const rawSessions = Array.isArray(data.sessions) ? data.sessions : [];
  const sessions = rawSessions
      .map((item) => {
        if (!item || typeof item !== "object") return null;
        const inMs = toUtcMillis(item.checkInAt);
        if (inMs === null) return null;
        const outMs = toUtcMillis(item.checkOutAt);
        return {
          checkInIso: new Date(inMs).toISOString(),
          checkOutIso: outMs !== null ? new Date(outMs).toISOString() : null,
          source: cleanText(item.source) || "owner_manual",
        };
      })
      .filter(Boolean);

  const checkInMs = toUtcMillis(data.checkInAt);
  const checkOutMs = toUtcMillis(data.checkOutAt);
  return {
    id,
    studentId: cleanText(data.studentId),
    studentCode: cleanText(data.studentCode),
    shiftId: cleanText(data.shiftId),
    shiftName: cleanText(data.shiftName),
    roomName: cleanText(data.roomName),
    seatId: cleanText(data.seatId),
    dateKey: cleanText(data.dateKey),
    monthKey: cleanText(data.monthKey),
    status: cleanText(data.status) || "present",
    checkState: cleanText(data.checkState) || "none",
    markedSource: cleanText(data.markedSource) || "owner_manual",
    checkInIso: checkInMs !== null ? new Date(checkInMs).toISOString() : null,
    checkOutIso:
      checkOutMs !== null ? new Date(checkOutMs).toISOString() : null,
    totalDurationMinutes: Math.max(
        0,
        readInt(data.totalDurationMinutes, 0),
    ),
    sessions,
  };
}

function createCreateStudentLinkCodeHandler({
  firestore,
  firebaseAuth,
  assertNotBlocked,
  now = Date.now,
  randomInt = crypto.randomInt,
}) {
  return async (request) => {
    const ownerUid = cleanText(request && request.auth && request.auth.uid);
    if (!ownerUid) {
      throw new HttpsError("unauthenticated", "Please log in to continue.");
    }
    await assertNotStudentAccountClaims({
      firebaseAuth,
      request,
      uid: ownerUid,
    });
    await assertNotStudentProfileDocument(firestore, ownerUid);
    await assertNotBlocked(firestore, ownerUid);

    const studentId = cleanText(request.data && request.data.studentId);
    if (!studentId) {
      throw new HttpsError("invalid-argument", "Student ID is required.");
    }

    const nowMs = now();
    const expiresAtMs = nowMs + LINK_CODE_TTL_MS;
    const subRef = firestore.doc(`users/${ownerUid}/subscription/current`);
    const libRef = firestore.doc(
        `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`,
    );
    const ownerProfileRef = firestore.doc(`users/${ownerUid}/profile/main`);
    const studentRef = firestore.doc(
        `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}/students/${studentId}`,
    );
    const appLinkRef = firestore.doc(
        `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}/student_app_links/${studentId}`,
    );

    return firestore.runTransaction(async (transaction) => {
      const [subSnap, libSnap, ownerProfSnap, studentSnap, appLinkSnap] =
        await Promise.all([
          transaction.get(subRef),
          transaction.get(libRef),
          transaction.get(ownerProfileRef),
          transaction.get(studentRef),
          transaction.get(appLinkRef),
        ]);

      if (!isSubscriptionActiveAt(subSnap.data(), nowMs)) {
        throw new HttpsError(
            "failed-precondition",
            "An active subscription is required to link Student App.",
        );
      }
      if (!studentSnap.exists || studentSnap.data().isDeleted === true) {
        throw new HttpsError("not-found", "Student record not found.");
      }
      if (appLinkSnap.exists && cleanText(appLinkSnap.data().studentAuthUid)) {
        const linkedEmail = cleanText(appLinkSnap.data().studentEmail);
        const linkedCode = cleanText(appLinkSnap.data().globalStudentCode);
        throw new HttpsError(
            "already-exists",
            `Already linked to ${linkedEmail || linkedCode || "a Student App account"}. Unlink first to re-link.`,
        );
      }

      const studentData = studentSnap.data() || {};
      const libData = libSnap.data() || {};
      const ownerProfData = ownerProfSnap.data() || {};
      const libraryName =
        cleanText(libData.libraryName) ||
        cleanText(ownerProfData.libraryName) ||
        "Suneha Library";
      const libraryCode =
        cleanText(libData.libraryCode) ||
        cleanText(ownerProfData.libraryCode) ||
        cleanText(ownerProfData.username) ||
        cleanText(libData.username) ||
        DEFAULT_LIBRARY_ID;

      let code = "";
      let codeRef = null;
      for (let attempt = 0; attempt < 15; attempt++) {
        const candidate = String(randomInt(100000, 1000000));
        const candidateRef = firestore.doc(`student_link_codes/${candidate}`);
        const candidateSnap = await transaction.get(candidateRef);
        if (!candidateSnap.exists) {
          code = candidate;
          codeRef = candidateRef;
          break;
        }
        const existingData = candidateSnap.data() || {};
        const expMs = toUtcMillis(existingData.expiresAt) || 0;
        if (existingData.used === true || expMs < nowMs) {
          code = candidate;
          codeRef = candidateRef;
          break;
        }
      }

      if (!codeRef) {
        throw new HttpsError(
            "resource-exhausted",
            "Could not allocate a link code right now. Please try again.",
        );
      }

      transaction.set(codeRef, {
        code,
        ownerUid,
        libraryId: DEFAULT_LIBRARY_ID,
        libraryCode,
        libraryName,
        studentId,
        studentCode: cleanText(studentData.studentCode),
        studentName: cleanText(studentData.studentName),
        used: false,
        expiresAt: Timestamp.fromMillis(expiresAtMs),
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });

      return {
        code,
        expiresAtMs,
        studentId,
        studentName: cleanText(studentData.studentName),
        studentCode: cleanText(studentData.studentCode),
      };
    });
  };
}

function applySeatStudentLinkWrites({
  transaction,
  profileRef,
  profileData,
  appLinkRef,
  appLinkSnap,
  studentSnap,
  ownerUid,
  libraryId,
  libraryCode,
  libraryName,
  studentId,
  fallbackStudentCode = "",
  studentUid,
  deviceIdHash = "",
  deviceLabel = "",
}) {
  if (!studentSnap.exists || (studentSnap.data() || {}).isDeleted === true) {
    throw new HttpsError(
        "not-found",
        "Student record no longer exists in this library.",
    );
  }

  const currentProfile = profileData || {};
  const alreadyLinkedOwner = cleanText(currentProfile.linkedLibraryOwnerUid);
  const alreadyLinkedStudentId = cleanText(
      currentProfile.linkedLibraryStudentDocId,
  );
  if (
    alreadyLinkedOwner &&
    (alreadyLinkedOwner !== ownerUid || alreadyLinkedStudentId !== studentId)
  ) {
    throw new HttpsError(
        "already-exists",
        "This Student App account is already connected to another library seat.",
    );
  }

  if (appLinkSnap.exists) {
    const linkedAuthUid = cleanText((appLinkSnap.data() || {}).studentAuthUid);
    if (linkedAuthUid && linkedAuthUid !== studentUid) {
      throw new HttpsError(
          "already-exists",
          "This student seat is already linked to another Student App account.",
      );
    }
  }

  const studentData = studentSnap.data() || {};
  const resolvedStudentCode =
    cleanText(studentData.studentCode) || cleanText(fallbackStudentCode);
  const resolvedStudentName = cleanText(studentData.studentName);

  transaction.set(
      profileRef,
      {
        linkedLibraryOwnerUid: ownerUid,
        linkedLibraryCode: libraryCode,
        linkedLibraryName: libraryName,
        linkedLibraryStudentDocId: studentId,
        linkedLibraryStudentCode: resolvedStudentCode,
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
  );

  const cleanDeviceHash = cleanText(deviceIdHash);
  const existingBoundHash = appLinkSnap.exists ?
    cleanText((appLinkSnap.data() || {}).boundDeviceIdHash) :
    "";
  const shouldBindOnLink = Boolean(cleanDeviceHash && !existingBoundHash);

  transaction.set(
      appLinkRef,
      {
        ownerUid,
        libraryId,
        studentId,
        studentCode: resolvedStudentCode,
        studentName: resolvedStudentName,
        studentAuthUid: studentUid,
        globalStudentCode: cleanText(currentProfile.globalStudentCode),
        studentEmail: cleanText(currentProfile.email),
        ...(shouldBindOnLink ?
          {
            boundDeviceIdHash: cleanDeviceHash,
            boundDeviceLabel: cleanText(deviceLabel) || "Verified Phone",
            deviceBoundAt: FieldValue.serverTimestamp(),
          } :
          {}),
        linkedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      {merge: true},
  );

  return {
    linkedLibraryOwnerUid: ownerUid,
    linkedLibraryCode: libraryCode,
    linkedLibraryName: libraryName,
    linkedLibraryStudentDocId: studentId,
    linkedLibraryStudentCode: resolvedStudentCode,
    studentName: resolvedStudentName,
    seatId: cleanText(studentData.seatId),
    roomName: cleanText(studentData.roomName),
  };
}

function createRedeemStudentLinkCodeHandler({firestore, now = Date.now}) {
  return async (request) => {
    const {studentUid, profileRef} = await assertVerifiedStudentCaller({
      firestore,
      request,
    });

    const rawCode = cleanText(request.data && request.data.code);
    if (!/^[0-9]{6}$/.test(rawCode)) {
      throw new HttpsError(
          "invalid-argument",
          "Enter the valid 6-digit link code from your library owner.",
      );
    }

    const nowMs = now();
    await consumeStudentRateLimit({
      firestore,
      collection: "student_link_rate_limits",
      key: studentUid,
      nowMs,
      limitMessage: "Too many link code attempts. Please wait 15 minutes or request Owner Approval instead.",
    });

    const rawDeviceId = cleanText(request.data && request.data.deviceId);
    const deviceIdHash = hashStudentDeviceId(rawDeviceId);
    const deviceLabel = deviceIdHash ?
      formatStudentDeviceLabel(
          request.data && request.data.deviceLabel,
          rawDeviceId,
      ) :
      "";
    const codeRef = firestore.doc(`student_link_codes/${rawCode}`);

    return firestore.runTransaction(async (transaction) => {
      const codeSnap = await transaction.get(codeRef);
      if (!codeSnap.exists) {
        throw new HttpsError(
            "not-found",
            "Invalid link code. Check the 6-digit code and try again.",
        );
      }

      const codeData = codeSnap.data() || {};
      const expMs = toUtcMillis(codeData.expiresAt) || 0;
      if (codeData.used === true || expMs < nowMs) {
        throw new HttpsError(
            "failed-precondition",
            "This link code has expired or already been used. Ask your owner for a new code.",
        );
      }

      const ownerUid = cleanText(codeData.ownerUid);
      const libraryId = cleanText(codeData.libraryId) || DEFAULT_LIBRARY_ID;
      const studentId = cleanText(codeData.studentId);
      const studentCode = cleanText(codeData.studentCode);
      const libraryCode = cleanText(codeData.libraryCode) || libraryId;
      const libraryName = cleanText(codeData.libraryName) || "Library";

      const subRef = firestore.doc(`users/${ownerUid}/subscription/current`);
      const studentRef = firestore.doc(
          `users/${ownerUid}/libraries/${libraryId}/students/${studentId}`,
      );
      const appLinkRef = firestore.doc(
          `users/${ownerUid}/libraries/${libraryId}/student_app_links/${studentId}`,
      );

      const [profileSnap, subSnap, studentSnap, appLinkSnap] =
        await Promise.all([
          transaction.get(profileRef),
          transaction.get(subRef),
          transaction.get(studentRef),
          transaction.get(appLinkRef),
        ]);

      if (!isSubscriptionActiveAt(subSnap.data(), nowMs)) {
        throw new HttpsError(
            "failed-precondition",
            "This library's subscription is currently inactive.",
        );
      }

      const linkedSummary = applySeatStudentLinkWrites({
        transaction,
        profileRef,
        profileData: profileSnap.exists ? profileSnap.data() : {},
        appLinkRef,
        appLinkSnap,
        studentSnap,
        ownerUid,
        libraryId,
        libraryCode,
        libraryName,
        studentId,
        fallbackStudentCode: studentCode,
        studentUid,
        deviceIdHash,
        deviceLabel,
      });

      transaction.set(
          codeRef,
          {
            used: true,
            usedByStudentUid: studentUid,
            usedAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
      );

      return {
        linked: true,
        linkedLibraryOwnerUid: linkedSummary.linkedLibraryOwnerUid,
        linkedLibraryCode: linkedSummary.linkedLibraryCode,
        linkedLibraryName: linkedSummary.linkedLibraryName,
        linkedLibraryStudentDocId: linkedSummary.linkedLibraryStudentDocId,
        linkedLibraryStudentCode: linkedSummary.linkedLibraryStudentCode,
      };
    });
  };
}

function createUnlinkStudentLibraryHandler({firestore, firebaseAuth}) {
  return async (request) => {
    const callerUid = cleanText(request && request.auth && request.auth.uid);
    if (!callerUid) {
      throw new HttpsError("unauthenticated", "Please log in to continue.");
    }

    const requestedStudentId = cleanText(
        request.data && request.data.studentId,
    );

    if (requestedStudentId) {
      // Owner-initiated unlink
      await assertNotStudentAccountClaims({
        firebaseAuth,
        request,
        uid: callerUid,
      });
      await assertNotStudentProfileDocument(firestore, callerUid);

      const appLinkRef = firestore.doc(
          `users/${callerUid}/libraries/${DEFAULT_LIBRARY_ID}/student_app_links/${requestedStudentId}`,
      );

      return firestore.runTransaction(async (transaction) => {
        const linkSnap = await transaction.get(appLinkRef);
        if (!linkSnap.exists) return {unlinked: true};

        const studentAuthUid = cleanText(linkSnap.data().studentAuthUid);
        let profileRef = null;
        let profileSnap = null;
        if (studentAuthUid) {
          profileRef = firestore.doc(`student_profiles/${studentAuthUid}`);
          profileSnap = await transaction.get(profileRef);
        }

        // Perform all writes strictly after reads.
        transaction.delete(appLinkRef);

        if (profileRef && profileSnap && profileSnap.exists) {
          const pData = profileSnap.data() || {};
          if (
            cleanText(pData.linkedLibraryOwnerUid) === callerUid &&
            cleanText(pData.linkedLibraryStudentDocId) === requestedStudentId
          ) {
            transaction.set(
                profileRef,
                {
                  linkedLibraryOwnerUid: FieldValue.delete(),
                  linkedLibraryCode: FieldValue.delete(),
                  linkedLibraryName: FieldValue.delete(),
                  linkedLibraryStudentDocId: FieldValue.delete(),
                  linkedLibraryStudentCode: FieldValue.delete(),
                  updatedAt: FieldValue.serverTimestamp(),
                },
                {merge: true},
            );
          }
        }
        return {unlinked: true};
      });
    }

    // Student-initiated unlink
    const {studentUid, profileRef} = await assertVerifiedStudentCaller({
      firestore,
      request,
    });

    return firestore.runTransaction(async (transaction) => {
      const profileSnap = await transaction.get(profileRef);
      const pData = profileSnap.data() || {};
      const ownerUid = cleanText(pData.linkedLibraryOwnerUid);
      const studentId = cleanText(pData.linkedLibraryStudentDocId);

      let appLinkRef = null;
      let linkSnap = null;
      if (ownerUid && studentId) {
        appLinkRef = firestore.doc(
            `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}/student_app_links/${studentId}`,
        );
        linkSnap = await transaction.get(appLinkRef);
      }

      // Perform all writes strictly after reads.
      transaction.set(
          profileRef,
          {
            linkedLibraryOwnerUid: FieldValue.delete(),
            linkedLibraryCode: FieldValue.delete(),
            linkedLibraryName: FieldValue.delete(),
            linkedLibraryStudentDocId: FieldValue.delete(),
            linkedLibraryStudentCode: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
      );

      if (
        appLinkRef &&
        linkSnap &&
        linkSnap.exists &&
        cleanText(linkSnap.data().studentAuthUid) === studentUid
      ) {
        transaction.delete(appLinkRef);
      }
      return {unlinked: true};
    });
  };
}

function createGetStudentLibraryDashboardHandler({firestore, now = Date.now}) {
  return async (request) => {
    const {studentUid, profileData} = await assertVerifiedStudentCaller({
      firestore,
      request,
    });

    const ownerUid = cleanText(profileData.linkedLibraryOwnerUid);
    const studentId = cleanText(profileData.linkedLibraryStudentDocId);
    if (!ownerUid || !studentId) {
      return {linked: false};
    }

    const nowMs = now();
    const todayKeys = istKeysFromMillis(nowMs);
    const requestedMonthKey = cleanText(request.data && request.data.monthKey);
    const targetMonthKey = /^[0-9]{4}-[0-9]{2}$/.test(requestedMonthKey) ?
      requestedMonthKey :
      todayKeys.monthKey;

    const libPath = `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
    const [
      linkSnap,
      studentSnap,
      libSnap,
      ownerProfileSnap,
      subSnap,
      settingsSnap,
    ] = await Promise.all([
      firestore.doc(`${libPath}/student_app_links/${studentId}`).get(),
      firestore.doc(`${libPath}/students/${studentId}`).get(),
      firestore.doc(libPath).get(),
      firestore.doc(`users/${ownerUid}/profile/main`).get(),
      firestore.doc(`users/${ownerUid}/subscription/current`).get(),
      firestore.doc(`${libPath}/attendance_settings/config`).get(),
    ]);

    if (
      !linkSnap.exists ||
      cleanText(linkSnap.data().studentAuthUid) !== studentUid
    ) {
      return {linked: false, reason: "link_revoked"};
    }
    if (!studentSnap.exists || studentSnap.data().isDeleted === true) {
      return {linked: false, reason: "student_removed"};
    }

    const studentData = studentSnap.data() || {};
    const linkData = linkSnap.data() || {};
    const libData = libSnap.data() || {};
    const ownerData = ownerProfileSnap.data() || {};
    const subData = subSnap.data() || {};
    const settingsData = settingsSnap.exists ? (settingsSnap.data() || {}) : {};
    const requireSingleDeviceLock =
      typeof settingsData.requireSingleDeviceLock === "boolean" ?
        settingsData.requireSingleDeviceLock :
        true;
    const boundDeviceIdHash = cleanText(linkData.boundDeviceIdHash);
    const boundDeviceLabel = cleanText(linkData.boundDeviceLabel);
    const incomingDeviceHash = hashStudentDeviceId(
        request.data && request.data.deviceId,
    );
    const deviceBound = Boolean(boundDeviceIdHash);
    const isCurrentDeviceAuthorized =
      !requireSingleDeviceLock ||
      !deviceBound ||
      (Boolean(incomingDeviceHash) && incomingDeviceHash === boundDeviceIdHash);

    const shiftId = cleanText(studentData.shiftId);
    const shiftKey = normalizeShiftKey(shiftId);
    const todayRecordId = buildRecordId({
      dateKey: todayKeys.dateKey,
      shiftKey,
      studentId,
    });

    const [todayRecSnap, monthRecSnap, feesSnap] = await Promise.all([
      firestore.doc(`${libPath}/attendance_records/${todayRecordId}`).get(),
      firestore
          .collection(`${libPath}/attendance_records`)
          .where("studentId", "==", studentId)
          .where("monthKey", "==", targetMonthKey)
          .get(),
      firestore
          .collection(`${libPath}/fee_transactions`)
          .where("studentId", "==", studentId)
          .get(),
    ]);

    const monthRecords = monthRecSnap.docs
        .map((doc) => serializeAttendanceRecord(doc.id, doc.data() || {}))
        .sort((a, b) => b.dateKey.localeCompare(a.dateKey));

    const payments = feesSnap.docs
        .map((doc) => {
          const d = doc.data() || {};
          const ms =
            toUtcMillis(d.createdAt) ||
            toUtcMillis(d.paymentDate) ||
            nowMs;
          return {
            id: doc.id,
            dateIso: new Date(ms).toISOString(),
            amount: Math.round(
                readFiniteNumber(
                    firstDefined(d.amountPaid, d.paidAmount, d.amount),
                    0,
                ),
            ),
            receiptNumber: cleanText(d.receiptNo || d.receiptNumber) || doc.id,
            paymentMethod: cleanText(d.paymentMode || d.mode) || "Cash",
            notes: cleanText(d.notes),
          };
        })
        .sort((a, b) => b.dateIso.localeCompare(a.dateIso))
        .slice(0, 10);

    const joinMs = toUtcMillis(studentData.createdAt) || nowMs;
    const dueMs = toUtcMillis(studentData.nextDueDate) || nowMs;
    const subscriptionActive = isSubscriptionActiveAt(subData, nowMs);

    const membershipStatus =
      cleanText(studentData.studentType).toLowerCase() === "demo" ?
        "active" :
        dueMs >= nowMs || readFiniteNumber(studentData.pendingFee, 0) <= 0 ?
          "active" :
          "expired";

    const shiftStart = cleanText(studentData.shiftStartTime);
    const shiftEnd = cleanText(studentData.shiftEndTime);
    const shiftTimings =
      shiftStart && shiftEnd ? `${shiftStart} – ${shiftEnd}` : "Flexible";

    return {
      linked: true,
      serverNowMs: nowMs,
      todayDateKey: todayKeys.dateKey,
      monthKey: targetMonthKey,
      libraryActive: subscriptionActive,
      membership: {
        libraryId: cleanText(profileData.linkedLibraryCode) || DEFAULT_LIBRARY_ID,
        libraryName:
          cleanText(libData.libraryName) ||
          cleanText(ownerData.libraryName) ||
          cleanText(profileData.linkedLibraryName) ||
          "Suneha Library",
        studentId: cleanText(studentData.studentCode) || studentId,
        seatNumber: cleanText(studentData.seatId) || "Not Assigned",
        room: cleanText(studentData.roomName) || "General",
        shiftName: cleanText(studentData.shiftName) || "General",
        shiftTimings,
        joiningDateIso: new Date(joinMs).toISOString(),
        status: membershipStatus,
        monthlyFee: Math.round(
            readFiniteNumber(
                firstDefined(studentData.currentCycleFee, studentData.feeAmount),
                0,
            ),
        ),
        pendingFee: Math.round(
            readFiniteNumber(
                firstDefined(studentData.pendingFee, studentData.pendingFeeAmount),
                0,
            ),
        ),
        dueDateIso: new Date(dueMs).toISOString(),
        paymentHistory: payments,
        notices: [],
        ownerPhone:
          cleanText(ownerData.phone) || cleanText(libData.phone) || null,
        ownerEmail: cleanText(ownerData.email) || null,
        address:
          cleanText(libData.address) || cleanText(ownerData.address) || null,
      },
      scanPolicy: {
        qrConfigured: settingsSnap.exists && Boolean(cleanText(settingsData.qrSecret)),
        qrMode: cleanText(settingsData.qrMode) || "printed_simple",
        allowedRadiusMeters: Math.max(
            20,
            readInt(settingsData.allowedRadiusMeters, 100),
        ),
        minCheckoutGapMinutes: Math.max(
            0,
            readInt(settingsData.minCheckoutGapMinutes, 10),
        ),
        allowMultipleSessionsPerDay:
          typeof settingsData.allowMultipleSessionsPerDay === "boolean" ?
            settingsData.allowMultipleSessionsPerDay :
            true,
        requireSingleDeviceLock,
        deviceBound,
        isCurrentDeviceAuthorized,
        boundDeviceLabel,
      },
      todayRecord:
        todayRecSnap.exists && todayRecSnap.data() ?
          serializeAttendanceRecord(todayRecSnap.id, todayRecSnap.data()) :
          null,
      monthRecords,
    };
  };
}

function createScanLibraryAttendanceQrHandler({firestore, now = Date.now}) {
  return async (request) => {
    const {studentUid, profileData} = await assertVerifiedStudentCaller({
      firestore,
      request,
    });

    const parsedQr = parseDeskQrPayload(request.data && request.data.qrData);
    if (!parsedQr) {
      throw new HttpsError(
          "invalid-argument",
          "Invalid QR code. Scan your Library Desk Attendance QR.",
      );
    }

    const linkedOwnerUid = cleanText(profileData.linkedLibraryOwnerUid);
    const linkedStudentId = cleanText(profileData.linkedLibraryStudentDocId);
    if (!linkedOwnerUid || !linkedStudentId) {
      throw new HttpsError(
          "failed-precondition",
          "Your Student App is not linked to a library yet.",
      );
    }
    if (
      parsedQr.lib !== linkedOwnerUid ||
      parsedQr.lid !== DEFAULT_LIBRARY_ID
    ) {
      throw new HttpsError(
          "permission-denied",
          "This Desk QR belongs to a different library than your membership.",
      );
    }

    const nowMs = now();
    const {dateKey, monthKey} = istKeysFromMillis(nowMs);
    const nowTs = Timestamp.fromMillis(nowMs);

    const libPath = `users/${linkedOwnerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
    const subRef = firestore.doc(`users/${linkedOwnerUid}/subscription/current`);
    const linkRef = firestore.doc(`${libPath}/student_app_links/${linkedStudentId}`);
    const studentRef = firestore.doc(`${libPath}/students/${linkedStudentId}`);
    const settingsRef = firestore.doc(`${libPath}/attendance_settings/config`);
    const summaryRef = firestore.doc(`${libPath}/attendance_daily_summary/${dateKey}`);

    return firestore.runTransaction(async (transaction) => {
      const [subSnap, linkSnap, studentSnap, settingsSnap, summarySnap] =
        await Promise.all([
          transaction.get(subRef),
          transaction.get(linkRef),
          transaction.get(studentRef),
          transaction.get(settingsRef),
          transaction.get(summaryRef),
        ]);

      if (!isSubscriptionActiveAt(subSnap.data(), nowMs)) {
        throw new HttpsError(
            "failed-precondition",
            "Library subscription is inactive right now.",
        );
      }
      if (!linkSnap.exists || cleanText(linkSnap.data().studentAuthUid) !== studentUid) {
        throw new HttpsError(
            "permission-denied",
            "Student link is no longer active. Please re-link with your owner.",
        );
      }
      if (!studentSnap.exists || studentSnap.data().isDeleted === true) {
        throw new HttpsError(
            "not-found",
            "Your student seat record was not found in this library.",
        );
      }
      if (!settingsSnap.exists) {
        throw new HttpsError(
            "failed-precondition",
            "Library Desk QR is not configured yet.",
        );
      }

      const settings = settingsSnap.data() || {};
      const linkData = linkSnap.data() || {};
      const requireDeviceLock =
        typeof settings.requireSingleDeviceLock === "boolean" ?
          settings.requireSingleDeviceLock :
          true;
      const rawDeviceId = cleanText(request.data && request.data.deviceId);
      const rawDeviceLabel = cleanText(request.data && request.data.deviceLabel);
      const incomingDeviceHash = hashStudentDeviceId(rawDeviceId);
      const existingDeviceHash = cleanText(linkData.boundDeviceIdHash);
      const existingDeviceLabel =
        cleanText(linkData.boundDeviceLabel) || "registered primary phone";
      let pendingDeviceBind = null;

      if (requireDeviceLock) {
        if (!incomingDeviceHash) {
          throw new HttpsError(
              "failed-precondition",
              "Device verification is required to mark attendance. Please update Suneha Student App and try again.",
          );
        }
        if (existingDeviceHash && existingDeviceHash !== incomingDeviceHash) {
          throw new HttpsError(
              "permission-denied",
              `Attendance is locked to your primary phone (${existingDeviceLabel}). Ask your Library Owner to reset your registered device before scanning from another phone.`,
          );
        }
        if (!existingDeviceHash) {
          pendingDeviceBind = {
            boundDeviceIdHash: incomingDeviceHash,
            boundDeviceLabel: formatStudentDeviceLabel(rawDeviceLabel, rawDeviceId),
            deviceBoundAt: nowTs,
            updatedAt: FieldValue.serverTimestamp(),
          };
        }
      }

      const expectedSecret = cleanText(settings.qrSecret);
      const expectedVersion = readInt(settings.qrVersion, 1);
      if (
        !expectedSecret ||
        parsedQr.key !== expectedSecret ||
        parsedQr.version !== expectedVersion
      ) {
        throw new HttpsError(
            "permission-denied",
            "This Desk QR code is outdated. Please scan the latest QR displayed by your library.",
        );
      }

      const qrMode = cleanText(settings.qrMode) || "printed_simple";
      if (qrMode === "printed_gps") {
        const libLat = settings.libraryLat;
        const libLng = settings.libraryLng;
        const radiusM = Math.max(20, readInt(settings.allowedRadiusMeters, 100));
        const stuLat = request.data && request.data.lat;
        const stuLng = request.data && request.data.lng;
        if (
          typeof libLat !== "number" ||
          typeof libLng !== "number"
        ) {
          throw new HttpsError(
              "failed-precondition",
              "Library GPS location is not set by the owner.",
          );
        }
        if (typeof stuLat !== "number" || typeof stuLng !== "number") {
          throw new HttpsError(
              "failed-precondition",
              "Location permission is required to verify you are inside the library.",
          );
        }
        const distanceM = haversineDistanceMeters(
            stuLat,
            stuLng,
            libLat,
            libLng,
        );
        if (distanceM > radiusM) {
          throw new HttpsError(
              "permission-denied",
              `You appear ${Math.round(distanceM)}m away. Scan inside the library (within ${radiusM}m).`,
          );
        }
      }

      const studentData = studentSnap.data() || {};
      const shiftId = cleanText(studentData.shiftId);
      const shiftKey = normalizeShiftKey(shiftId);
      const recordId = buildRecordId({
        dateKey,
        shiftKey,
        studentId: linkedStudentId,
      });
      const recordRef = firestore.doc(`${libPath}/attendance_records/${recordId}`);
      const recordSnap = await transaction.get(recordRef);

      const previousRecord =
        recordSnap.exists && recordSnap.data() ?
          {id: recordId, ...recordSnap.data()} :
          null;

      const baseSummary = cloneSummary(
          summarySnap.exists ? summarySnap.data() : null,
          {
            ownerUid: linkedOwnerUid,
            libraryId: DEFAULT_LIBRARY_ID,
            dateKey,
            monthKey,
          },
      );

      const allowMulti =
        typeof settings.allowMultipleSessionsPerDay === "boolean" ?
          settings.allowMultipleSessionsPerDay :
          true;
      const minGapMin = Math.max(0, readInt(settings.minCheckoutGapMinutes, 10));

      let action = "checked_in";
      let nextRecord;

      if (
        !previousRecord ||
        (cleanText(previousRecord.status) !== "present" &&
          cleanText(previousRecord.status) !== "late") ||
        cleanText(previousRecord.checkState) === "none"
      ) {
        const nextStatus =
          cleanText(previousRecord && previousRecord.status) === "late" ?
            "late" :
            "present";
        const sessions = Array.isArray(previousRecord && previousRecord.sessions) ?
          [...previousRecord.sessions] :
          [];
        sessions.push({
          checkInAt: nowTs,
          source: "student_qr",
        });

        nextRecord = {
          ownerUid: linkedOwnerUid,
          libraryId: DEFAULT_LIBRARY_ID,
          studentId: linkedStudentId,
          studentCode: cleanText(studentData.studentCode),
          studentName: cleanText(studentData.studentName),
          shiftId,
          shiftKey,
          shiftName: cleanText(studentData.shiftName) || "Default",
          roomId: cleanText(studentData.roomId),
          roomName: cleanText(studentData.roomName),
          seatId: cleanText(studentData.seatId),
          seatDocId: cleanText(studentData.seatDocId),
          studentType: cleanText(studentData.studentType) || "booked",
          dateKey,
          monthKey,
          status: nextStatus,
          checkState: "inside",
          markedSource: "student_qr",
          checkInAt:
            (previousRecord && previousRecord.checkInAt) || nowTs,
          checkOutAt: null,
          totalDurationMinutes: Math.max(
              0,
              readInt(previousRecord && previousRecord.totalDurationMinutes, 0),
          ),
          sessions,
          note: cleanText(previousRecord && previousRecord.note),
          createdAt:
            previousRecord && previousRecord.createdAt ?
              previousRecord.createdAt :
              FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        };
        action = "checked_in";
      } else if (cleanText(previousRecord.checkState) === "inside") {
        const sessions = Array.isArray(previousRecord.sessions) ?
          [...previousRecord.sessions] :
          [];
        const latestSession = sessions[sessions.length - 1];
        const latestInMs =
          toUtcMillis(latestSession && latestSession.checkInAt) ||
          toUtcMillis(previousRecord.checkInAt) ||
          nowMs;
        const elapsedMin = Math.floor((nowMs - latestInMs) / 60000);
        if (elapsedMin < minGapMin) {
          const waitMore = minGapMin - elapsedMin;
          throw new HttpsError(
              "failed-precondition",
              `Already checked in ${elapsedMin}m ago. Wait ${waitMore}m before checking out.`,
          );
        }

        if (sessions.length === 0) {
          sessions.push({
            checkInAt: Timestamp.fromMillis(latestInMs),
            checkOutAt: nowTs,
            source: "student_qr",
          });
        } else {
          sessions[sessions.length - 1] = {
            ...sessions[sessions.length - 1],
            checkOutAt: nowTs,
          };
        }

        const totalDurationMinutes = sessions.reduce((sum, entry) => {
          const inMs = toUtcMillis(entry.checkInAt);
          const outMs = toUtcMillis(entry.checkOutAt);
          if (inMs === null || outMs === null || outMs <= inMs) return sum;
          return sum + Math.floor((outMs - inMs) / 60000);
        }, 0);

        nextRecord = {
          ...previousRecord,
          checkState: "checked_out",
          checkOutAt: nowTs,
          totalDurationMinutes,
          sessions,
          markedSource: "student_qr",
          updatedAt: FieldValue.serverTimestamp(),
        };
        action = "checked_out";
      } else {
        if (!allowMulti) {
          throw new HttpsError(
              "failed-precondition",
              "You have already checked out for today.",
          );
        }
        const sessions = Array.isArray(previousRecord.sessions) ?
          [...previousRecord.sessions] :
          [];
        sessions.push({
          checkInAt: nowTs,
          source: "student_qr",
        });

        nextRecord = {
          ...previousRecord,
          checkState: "inside",
          checkOutAt: null,
          sessions,
          markedSource: "student_qr",
          updatedAt: FieldValue.serverTimestamp(),
        };
        action = "checked_in";
      }

      transaction.set(recordRef, nextRecord, {merge: Boolean(previousRecord)});

      if (pendingDeviceBind) {
        transaction.set(linkRef, pendingDeviceBind, {merge: true});
      }

      const nextSummary = applySummaryTransition(
          baseSummary,
          previousRecord,
          nextRecord,
      );
      transaction.set(
          summaryRef,
          {
            ...nextSummary,
            ...(summarySnap.exists ?
              {} :
              {createdAt: FieldValue.serverTimestamp()}),
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: summarySnap.exists},
      );

      return {
        action,
        dateKey,
        monthKey,
        record: serializeAttendanceRecord(recordId, {
          ...nextRecord,
          checkInAt:
            nextRecord.checkInAt === nowTs ? nowMs : nextRecord.checkInAt,
          checkOutAt:
            nextRecord.checkOutAt === nowTs ? nowMs : nextRecord.checkOutAt,
        }),
      };
    });
  };
}

exports.createStudentLinkCode = onCall(
    createCreateStudentLinkCodeHandler({
      firestore: getFirestore(),
      firebaseAuth: require("firebase-admin/auth").getAuth(),
      assertNotBlocked: assertOwnerNotBlocked,
    }),
);

exports.redeemStudentLinkCode = onCall(
    createRedeemStudentLinkCodeHandler({
      firestore: getFirestore(),
    }),
);

exports.unlinkStudentLibrary = onCall(
    createUnlinkStudentLibraryHandler({
      firestore: getFirestore(),
      firebaseAuth: require("firebase-admin/auth").getAuth(),
    }),
);

exports.getStudentLibraryDashboard = onCall(
    createGetStudentLibraryDashboardHandler({
      firestore: getFirestore(),
    }),
);

exports.scanLibraryAttendanceQr = onCall(
    createScanLibraryAttendanceQrHandler({
      firestore: getFirestore(),
    }),
);

exports.shared = {
  DEFAULT_LIBRARY_ID,
  cleanText,
  readInt,
  readFiniteNumber,
  toUtcMillis,
  isSubscriptionActiveAt,
  haversineDistanceMeters,
  assertVerifiedStudentCaller,
  applySeatStudentLinkWrites,
  consumeStudentRateLimit,
  hashStudentDeviceId,
  formatStudentDeviceLabel,
};

exports._test = {
  istKeysFromMillis,
  normalizeShiftKey,
  parseDeskQrPayload,
  haversineDistanceMeters,
  applySummaryTransition,
  hashStudentDeviceId,
  formatStudentDeviceLabel,
  consumeStudentRateLimit,
  createCreateStudentLinkCodeHandler,
  createRedeemStudentLinkCodeHandler,
  createUnlinkStudentLibraryHandler,
  createGetStudentLibraryDashboardHandler,
  createScanLibraryAttendanceQrHandler,
};
