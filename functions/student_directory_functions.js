/* eslint-disable require-jsdoc, max-len */
"use strict";

const crypto = require("crypto");
const {getApps, initializeApp} = require("firebase-admin/app");
const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");
const {HttpsError, onCall} = require("firebase-functions/v2/https");

const {assertOwnerNotBlocked} = require("./owner_account_guard");
const {
  assertNotStudentAccountClaims,
  assertNotStudentProfileDocument,
} = require("./student_account_guard");
const {shared} = require("./student_library_functions");

if (getApps().length === 0) {
  initializeApp();
}

const {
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
} = shared;

const STUDENT_APP_FEATURE_KEYS = [
  "studentApp",
  "sunehaStudentApp",
  "studentAppListing",
  "studentDirectory",
];

function extractPlanStudentAppFlag(featuresObj) {
  if (!featuresObj || typeof featuresObj !== "object" || Array.isArray(featuresObj)) {
    return null;
  }
  for (const key of STUDENT_APP_FEATURE_KEYS) {
    if (typeof featuresObj[key] === "boolean") {
      return featuresObj[key];
    }
  }
  return null;
}

function resolveStudentAppEntitlement({subData, planData, nowMs}) {
  const safeSub = subData && typeof subData === "object" ? subData : {};
  const safePlan = planData && typeof planData === "object" ? planData : {};
  const subscriptionActive = isSubscriptionActiveAt(safeSub, nowMs);
  const planName =
    cleanText(safePlan.name) ||
    cleanText(safeSub.planName) ||
    cleanText(safeSub.entitlementSnapshot && safeSub.entitlementSnapshot.planName) ||
    cleanText(safeSub.planId) ||
    "Current Plan";
  const endMs = toUtcMillis(safeSub.endDate);
  const livePlanFlag = extractPlanStudentAppFlag(safePlan.features);
  const snapshotFlag = extractPlanStudentAppFlag(
      safeSub.entitlementSnapshot && safeSub.entitlementSnapshot.features,
  );
  const flatFlag = extractPlanStudentAppFlag(safeSub.features);

  let planIncludesStudentApp = true;
  if (livePlanFlag !== null) {
    planIncludesStudentApp = livePlanFlag;
  } else if (snapshotFlag !== null) {
    planIncludesStudentApp = snapshotFlag;
  } else if (flatFlag !== null) {
    planIncludesStudentApp = flatFlag;
  }

  return {
    subscriptionActive,
    planIncludesStudentApp,
    canAccessStudentApp: subscriptionActive && planIncludesStudentApp,
    planId: cleanText(safeSub.planId),
    planName,
    subscriptionStatus: cleanText(safeSub.status).toLowerCase() || "none",
    subscriptionEndDate: endMs ? new Date(endMs).toISOString() : null,
  };
}

function tokenizeQuery(rawQuery) {
  return cleanText(rawQuery)
      .toLowerCase()
      .split(/[\s,.-]+/)
      .map((t) => t.trim())
      .filter(Boolean);
}

function scoreLibraryMatch(pub, tokens, rawQuery) {
  if (!tokens.length) return 0;
  const name = cleanText(pub.name).toLowerCase();
  const city = cleanText(pub.city).toLowerCase();
  const state = cleanText(pub.state).toLowerCase();
  const address = cleanText(pub.address).toLowerCase();
  const pincode = cleanText(pub.pincode).toLowerCase();
  const code = cleanText(pub.libraryCode).toLowerCase();
  const desc = cleanText(pub.description).toLowerCase();
  const facilities = Array.isArray(pub.facilities) ?
    pub.facilities.map((f) => cleanText(f).toLowerCase()).join(" ") :
    "";
  const normalizedFacilities = facilities
      .replace(/air conditioning/g, "air conditioning ac")
      .replace(/wi-fi/g, "wi-fi wifi")
      .replace(/ro water/g, "ro water drinking water")
      .replace(/separate for girls/g, "separate for girls girls");
  const shifts = Array.isArray(pub.shifts) ?
    pub.shifts.map((s) => cleanText(s).toLowerCase()).join(" ") :
    "";
  const haystack = `${name} ${city} ${state} ${address} ${pincode} ${code} ${desc} ${normalizedFacilities} ${shifts}`;

  for (const token of tokens) {
    if (!haystack.includes(token)) return -1;
  }

  let score = 10;
  const q = cleanText(rawQuery).toLowerCase();
  if (q && pincode === q) score += 100;
  if (q && name.startsWith(q)) score += 70;
  else if (q && name.includes(q)) score += 45;
  if (q && city === q) score += 55;
  else if (q && city.includes(q)) score += 30;
  for (const token of tokens) {
    if (name.includes(token)) score += 20;
    if (city.includes(token)) score += 14;
    if (pincode.includes(token)) score += 18;
    if (address.includes(token)) score += 10;
  }
  return score;
}

function derivePublicLibraryId(ownerUid) {
  const hash = crypto
      .createHash("sha256")
      .update(`suneha_pub:${cleanText(ownerUid)}`)
      .digest("hex")
      .slice(0, 16);
  return `lib_${hash}`;
}

function sanitizeShortText(value, maxLen = 120) {
  const trimmed = cleanText(value);
  return trimmed.length > maxLen ? trimmed.slice(0, maxLen) : trimmed;
}

const MAX_LIBRARY_PHOTOS = 4;
const LIBRARY_CODE_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{1,22}[A-Za-z0-9]$/;
const RESERVED_LIBRARY_CODES = new Set([
  "default_library",
  "admin",
  "super_admin",
  "null",
  "undefined",
]);

function normalizeAndValidateLibraryCode(rawCode) {
  const trimmed = cleanText(rawCode);
  if (!trimmed) return null;
  if (
    !LIBRARY_CODE_PATTERN.test(trimmed) ||
    RESERVED_LIBRARY_CODES.has(trimmed.toLowerCase())
  ) {
    throw new HttpsError(
        "invalid-argument",
        "Library ID must be 3 to 24 characters using letters, numbers, '-' or '_'.",
    );
  }
  return {
    libraryCode: trimmed,
    libraryCodeLower: trimmed.toLowerCase(),
  };
}

function resolveEffectiveLibraryCode({
  cfgData = {},
  libData = {},
  profData = {},
  userData = {},
}) {
  return (
    firstCleanText(
        cfgData.libraryCode,
        libData.libraryCode,
        profData.libraryCode,
        userData.libraryCode,
        profData.username,
        libData.username,
        userData.username,
        userData.userId,
    ) || DEFAULT_LIBRARY_ID
  );
}

async function prepareLibraryCodeReservation({
  transaction,
  firestore,
  ownerUid,
  previousCode,
  nextCode,
  ownedCodes = [],
}) {
  const nextCodeLower = cleanText(nextCode).toLowerCase();
  const prevCodeLower = cleanText(previousCode).toLowerCase();
  const ownedCodeSet = new Set(
      ownedCodes.map((c) => cleanText(c).toLowerCase()).filter(Boolean),
  );
  const nextIndexRef = firestore.doc(`library_code_index/${nextCodeLower}`);
  const loginConflictRef = firestore.doc(`login_index/${nextCodeLower}`);
  const shouldCheckPrev = Boolean(
      prevCodeLower &&
      prevCodeLower !== nextCodeLower &&
      prevCodeLower !== DEFAULT_LIBRARY_ID,
  );
  const prevIndexRef = shouldCheckPrev ?
    firestore.doc(`library_code_index/${prevCodeLower}`) :
    null;

  const [nextIndexSnap, loginConflictSnap, prevIndexSnap] = await Promise.all([
    transaction.get(nextIndexRef),
    transaction.get(loginConflictRef),
    prevIndexRef ? transaction.get(prevIndexRef) : Promise.resolve(null),
  ]);

  const nextIndexData = nextIndexSnap.exists ? (nextIndexSnap.data() || {}) : {};
  const nextIndexOwner = firstCleanText(nextIndexData.ownerUid, nextIndexData.uid);
  if (nextIndexSnap.exists && nextIndexOwner !== ownerUid) {
    throw new HttpsError(
        "already-exists",
        "This Library ID is already in use by another library.",
    );
  }

  const loginData = loginConflictSnap.exists ? (loginConflictSnap.data() || {}) : {};
  const loginOwnerUid = firstCleanText(
      loginData.ownerUid,
      loginData.uid,
      loginData.userId,
  );
  const belongsToCurrentOwner =
    loginOwnerUid === ownerUid || ownedCodeSet.has(nextCodeLower);
  if (loginConflictSnap.exists && !belongsToCurrentOwner) {
    throw new HttpsError(
        "already-exists",
        "This Library ID is reserved by another library account.",
    );
  }

  return () => {
    if (nextCodeLower && nextCodeLower !== DEFAULT_LIBRARY_ID) {
      transaction.set(
          nextIndexRef,
          {
            ownerUid,
            libraryCode: nextCode,
            libraryCodeLower: nextCodeLower,
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
      );
    }
    const prevIndexOwner = prevIndexSnap && prevIndexSnap.exists ?
      firstCleanText((prevIndexSnap.data() || {}).ownerUid, (prevIndexSnap.data() || {}).uid) :
      "";
    if (
      prevIndexRef &&
      prevIndexSnap &&
      prevIndexSnap.exists &&
      prevIndexOwner === ownerUid &&
      typeof transaction.delete === "function"
    ) {
      transaction.delete(prevIndexRef);
    }
  };
}

async function syncLinkedStudentsLibraryIdentity({
  firestore,
  ownerUid,
  libraryCode,
  libraryName,
}) {
  try {
    const linksSnap = await firestore
        .collection(`users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}/student_app_links`)
        .get();
    const docs = linksSnap.docs || [];
    if (!docs.length) return;
    const seen = new Set();
    const writes = [];
    for (const docSnap of docs) {
      const d = docSnap.data() || {};
      const studentUid = cleanText(d.studentAuthUid);
      if (!studentUid || seen.has(studentUid)) continue;
      seen.add(studentUid);
      writes.push(studentUid);
    }
    for (const studentUid of writes.slice(0, 200)) {
      const profileRef = firestore.doc(`student_profiles/${studentUid}`);
      await profileRef.set(
          {
            ...(libraryCode ? {linkedLibraryCode: libraryCode} : {}),
            ...(libraryName ? {linkedLibraryName: libraryName} : {}),
            updatedAt: FieldValue.serverTimestamp(),
          },
          {merge: true},
      );
    }
  } catch (_) {
    // Non-fatal propagation to linked student display metadata.
  }
}

function isTrustedPhotoUrl(rawUrl) {
  const value = cleanText(rawUrl);
  if (!value) return true;
  try {
    const parsed = new URL(value);
    if (parsed.protocol !== "https:") return false;
    const host = parsed.hostname.toLowerCase();
    return (
      host === "firebasestorage.googleapis.com" ||
      host === "storage.googleapis.com" ||
      host.endsWith(".googleusercontent.com")
    );
  } catch (_) {
    return false;
  }
}

function sanitizeLibraryPhotoUrls(rawUrls, rawCoverUrl) {
  const normalized = [];
  const seen = new Set();

  const pushTrusted = (raw) => {
    const url = cleanText(raw);
    if (!url) return;
    if (!isTrustedPhotoUrl(url)) {
      throw new HttpsError("invalid-argument", "Invalid library photo URL.");
    }
    if (!seen.has(url)) {
      seen.add(url);
      normalized.push(url);
    }
  };

  if (Array.isArray(rawUrls)) {
    for (const item of rawUrls) {
      pushTrusted(item);
      if (normalized.length >= MAX_LIBRARY_PHOTOS) break;
    }
  }

  const requestedCover = cleanText(rawCoverUrl);
  if (requestedCover) {
    if (!isTrustedPhotoUrl(requestedCover)) {
      throw new HttpsError("invalid-argument", "Invalid cover photo URL.");
    }
    const ordered = [
      requestedCover,
      ...normalized.filter((u) => u !== requestedCover),
    ].slice(0, MAX_LIBRARY_PHOTOS);
    return {
      coverPhotoUrl: ordered[0] || "",
      photoUrls: ordered,
    };
  }

  return {
    coverPhotoUrl: normalized[0] || "",
    photoUrls: normalized,
  };
}

function readStoredLibraryPhotos(docData) {
  const data = docData || {};
  const list = Array.isArray(data.photoUrls) ?
    data.photoUrls
        .map((u) => cleanText(u))
        .filter((u) => u && isTrustedPhotoUrl(u)) :
    [];
  const deduped = [];
  const seen = new Set();
  const cover = cleanText(data.coverPhotoUrl);
  if (cover && isTrustedPhotoUrl(cover)) {
    seen.add(cover);
    deduped.push(cover);
  }
  for (const url of list) {
    if (!seen.has(url)) {
      seen.add(url);
      deduped.push(url);
    }
    if (deduped.length >= MAX_LIBRARY_PHOTOS) break;
  }
  return {
    coverPhotoUrl: deduped[0] || "",
    photoUrls: deduped,
  };
}

function normalizeClaimCode(raw) {
  return cleanText(raw).toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function normalizeClaimSeat(raw) {
  const cleaned = cleanText(raw).toUpperCase().replace(/[^A-Z0-9]/g, " ");
  if (!cleaned) return "";
  return cleaned
      .split(/\s+/)
      .filter(Boolean)
      .map((part) => (/^[0-9]+$/.test(part) ? String(Number.parseInt(part, 10)) : part))
      .join("-");
}

function normalizeClaimPhone(raw) {
  const digits = cleanText(raw).replace(/[^0-9]/g, "");
  return digits.length > 10 ? digits.slice(-10) : digits;
}

function normalizeClaimName(raw) {
  return cleanText(raw).toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
}

function maskPhoneLast4(rawPhone) {
  const digits = cleanText(rawPhone).replace(/[^0-9]/g, "");
  if (digits.length < 4) return "";
  return `••••${digits.slice(-4)}`;
}

function evaluateSeatClaimMatch({
  claim,
  activeStudents = [],
  linkedStudentIds = new Set(),
}) {
  const targetCode = normalizeClaimCode(claim.claimedStudentCode);
  const targetSeat = normalizeClaimSeat(claim.claimedSeatNumber || claim.requestedSeatNumber);
  const targetPhone = normalizeClaimPhone(claim.studentPhone);
  const targetName = normalizeClaimName(claim.studentName);

  let best = null;
  let bestScore = 0;

  for (const stu of activeStudents) {
    if (!stu || !stu.id || linkedStudentIds.has(stu.id)) continue;
    const stuCode = normalizeClaimCode(stu.studentCode);
    const stuSeat = normalizeClaimSeat(stu.seatId || stu.seatNumber);
    const stuPhone = normalizeClaimPhone(stu.phoneNumber || stu.mobile);
    const stuName = normalizeClaimName(stu.studentName);

    const codeMatch = Boolean(targetCode && stuCode && targetCode === stuCode);
    const seatMatch = Boolean(targetSeat && stuSeat && targetSeat === stuSeat);
    const phoneMatch = Boolean(
        targetPhone && targetPhone.length >= 7 && stuPhone && targetPhone === stuPhone,
    );
    const nameMatch = Boolean(
        targetName &&
        stuName &&
        (targetName === stuName ||
          (targetName.length >= 3 && stuName.includes(targetName)) ||
          (stuName.length >= 3 && targetName.includes(stuName))),
    );

    const matchedFields = [];
    let score = 0;
    if (codeMatch) {
      matchedFields.push("studentId");
      score += 40;
    }
    if (phoneMatch) {
      matchedFields.push("phone");
      score += 35;
    }
    if (seatMatch) {
      matchedFields.push("seat");
      score += 35;
    }
    if (nameMatch) {
      matchedFields.push("name");
      score += 20;
    }
    if (score === 0) continue;

    let level = "none";
    if (codeMatch && phoneMatch && (seatMatch || nameMatch)) {
      level = "exact";
    } else if (
      (phoneMatch && seatMatch) ||
      (codeMatch && (seatMatch || nameMatch)) ||
      (phoneMatch && nameMatch) ||
      score >= 40
    ) {
      level = "partial";
    }
    if (level === "none") continue;

    if (
      !best ||
      (level === "exact" && best.claimMatchLevel !== "exact") ||
      (level === best.claimMatchLevel && score > bestScore)
    ) {
      bestScore = score;
      best = {
        claimMatchLevel: level,
        matchedStudentDocId: cleanText(stu.id),
        matchedStudentName: cleanText(stu.studentName),
        matchedStudentCode: cleanText(stu.studentCode),
        matchedSeatNumber: cleanText(stu.seatId),
        matchedRoomName: cleanText(stu.roomName),
        matchedPhoneHint: maskPhoneLast4(stu.phoneNumber || stu.mobile),
        matchedFields,
      };
    }
  }

  return best || {
    claimMatchLevel: "none",
    matchedStudentDocId: "",
    matchedStudentName: "",
    matchedStudentCode: "",
    matchedSeatNumber: "",
    matchedRoomName: "",
    matchedPhoneHint: "",
    matchedFields: [],
  };
}

function sanitizeFacilities(rawList) {
  if (!Array.isArray(rawList)) return [];
  const seen = new Set();
  const out = [];
  for (const item of rawList) {
    const label = sanitizeShortText(item, 40);
    if (!label) continue;
    const key = label.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(label);
    if (out.length >= 20) break;
  }
  return out;
}

function sanitizeCoordinates(rawLat, rawLng) {
  const latStr = rawLat === undefined || rawLat === null ? "" : String(rawLat).trim();
  const lngStr = rawLng === undefined || rawLng === null ? "" : String(rawLng).trim();
  if (!latStr && !lngStr) {
    return {lat: null, lng: null};
  }
  if (!latStr || !lngStr) {
    throw new HttpsError(
        "invalid-argument",
        "Provide both Latitude and Longitude, or leave both empty.",
    );
  }
  const lat = readFiniteNumber(rawLat, NaN);
  const lng = readFiniteNumber(rawLng, NaN);
  if (
    !Number.isFinite(lat) ||
    !Number.isFinite(lng) ||
    lat < -90 ||
    lat > 90 ||
    lng < -180 ||
    lng > 180
  ) {
    throw new HttpsError(
        "invalid-argument",
        "Enter valid Latitude (-90..90) and Longitude (-180..180) coordinates.",
    );
  }
  if (lat === 0 && lng === 0) {
    return {lat: null, lng: null};
  }
  return {lat, lng};
}

function firstCleanText(...values) {
  for (const val of values) {
    const s = cleanText(val);
    if (s) return s;
  }
  return "";
}

function addressMapFrom(docData) {
  if (!docData || typeof docData.address !== "object" || docData.address === null || Array.isArray(docData.address)) {
    return {};
  }
  return docData.address;
}

function resolveOwnerPrefill({cfgData, libData, profData, userData}) {
  const libAddr = addressMapFrom(libData);
  const profAddr = addressMapFrom(profData);
  const userAddr = addressMapFrom(userData);

  const flatAddress = firstCleanText(
      cfgData.address,
      typeof libData.address === "string" ? libData.address : "",
      typeof profData.address === "string" ? profData.address : "",
      typeof userData.address === "string" ? userData.address : "",
      libAddr.street || libAddr.line1 || libAddr.landmark,
      profAddr.street || profAddr.line1 || profAddr.landmark,
      userAddr.street || userAddr.line1 || userAddr.landmark,
  );
  const townPart = firstCleanText(
      cfgData.city,
      libAddr.town,
      profAddr.town,
      userAddr.town,
      libData.town,
      profData.town,
      userData.town,
      libData.city,
      profData.city,
      userData.city,
      libAddr.district,
      profAddr.district,
      userAddr.district,
      profData.district,
      userData.district,
  );
  const statePart = firstCleanText(
      cfgData.state,
      libAddr.state,
      profAddr.state,
      userAddr.state,
      libData.state,
      profData.state,
      userData.state,
  );
  const pincodePart = firstCleanText(
      cfgData.pincode,
      libAddr.pincode || libAddr.pinCode,
      profAddr.pincode || profAddr.pinCode,
      userAddr.pincode || userAddr.pinCode,
      libData.pincode || libData.pinCode,
      profData.pincode || profData.pinCode,
      userData.pincode || userData.pinCode,
  );
  const combinedFallbackAddress = [
    firstCleanText(libAddr.town, profAddr.town, userAddr.town, profData.town, userData.town),
    firstCleanText(libAddr.district, profAddr.district, userAddr.district, profData.district, userData.district),
  ].filter(Boolean).join(", ");

  return {
    name: firstCleanText(cfgData.name, libData.libraryName, profData.libraryName, userData.libraryName) || "Suneha Library",
    city: townPart,
    state: statePart,
    pincode: pincodePart,
    address: flatAddress || combinedFallbackAddress,
    contactPhone: firstCleanText(cfgData.contactPhone, profData.phone, profData.mobile, libData.phone, libData.mobile, userData.phone, userData.mobile),
    libraryCode: resolveEffectiveLibraryCode({cfgData, libData, profData, userData}),
  };
}

function normalizeFeeNumber(rawVal) {
  const n = readFiniteNumber(rawVal, 0);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return Math.round(n * 100) / 100;
}

function parseShiftMinutes(raw) {
  const text = cleanText(raw).toUpperCase();
  const match = text.match(/^(\d{1,2}):(\d{2})(?:\s*([AP]M))?$/);
  if (!match) return null;
  let hour = parseInt(match[1], 10);
  const minute = parseInt(match[2], 10);
  const period = match[3] || null;
  if (!Number.isFinite(hour) || !Number.isFinite(minute) || minute > 59) {
    return null;
  }
  if (!period) {
    if (hour > 23) return null;
  } else {
    if (hour < 1 || hour > 12) return null;
    if (period === "AM") {
      if (hour === 12) hour = 0;
    } else if (hour !== 12) {
      hour += 12;
    }
  }
  return hour * 60 + minute;
}

function computeShiftTimeRange(startRaw, endRaw) {
  const startMinutes = parseShiftMinutes(startRaw);
  const endMinutes = parseShiftMinutes(endRaw);
  if (
    startMinutes === null ||
    endMinutes === null ||
    startMinutes === endMinutes
  ) {
    return null;
  }
  return {
    startMinutes,
    endMinutes,
    crossesMidnight: endMinutes <= startMinutes,
  };
}

function rangeSegments(range) {
  if (!range) return [];
  return range.crossesMidnight ?
    [
      [range.startMinutes, 1440],
      [0, range.endMinutes],
    ] :
    [[range.startMinutes, range.endMinutes]];
}

function shiftRangesOverlap(left, right) {
  if (!left || !right) return false;
  const leftSegs = rangeSegments(left);
  const rightSegs = rangeSegments(right);
  for (const l of leftSegs) {
    for (const r of rightSegs) {
      if (l[0] < r[1] && r[0] < l[1]) return true;
    }
  }
  return false;
}

function hasUnresolvedLegacyOccupancy(seatData) {
  const data = seatData || {};
  const legacyStudentId = cleanText(data.studentId);
  const status = cleanText(data.status).toLowerCase();
  const activeCount = Math.max(0, readInt(data.activeAssignmentCount, 0));
  return (
    legacyStudentId.length > 0 ||
    activeCount > 0 ||
    (status.length > 0 &&
      status !== "empty" &&
      status !== "available" &&
      status !== "vacant")
  );
}

function seatDisplayNumber(seatId, seatData) {
  const data = seatData || {};
  return (
    firstCleanText(
        data.seatNumber,
        data.seatLabel,
        data.seatNo,
        data.sheetNo,
        seatId,
    ) || seatId
  );
}

function buildShiftSummaries(shiftDocs) {
  const summaries = [];
  const options = [];
  let minFee = null;

  for (const docSnap of shiftDocs || []) {
    const data =
      (docSnap && typeof docSnap.data === "function" ? docSnap.data() : docSnap) ||
      {};
    if (data.isActive === false) continue;
    const shiftTitle = sanitizeShortText(data.shiftName, 60);
    if (!shiftTitle) continue;
    const start = sanitizeShortText(data.startTime, 20);
    const end = sanitizeShortText(data.endTime, 20);
    const timings = start && end ? `${start} - ${end}` : "";
    const rawFee =
      data.defaultMonthlyFee !== undefined && data.defaultMonthlyFee !== null ?
        data.defaultMonthlyFee :
        data.monthlyFee;
    const feeNum = normalizeFeeNumber(rawFee);
    const feeVal = feeNum > 0 ? Math.round(feeNum) : null;
    const billingCycleDays =
      readInt(
          data.defaultBillingCycleDays !== undefined &&
            data.defaultBillingCycleDays !== null ?
            data.defaultBillingCycleDays :
            data.billingCycleDays,
          30,
      ) || 30;

    if (feeVal !== null && feeVal > 0 && (minFee === null || feeVal < minFee)) {
      minFee = feeVal;
    }
    const summaryText = timings ?
      feeVal !== null ?
        `${shiftTitle}: ${timings} (₹${feeVal}/mo)` :
        `${shiftTitle}: ${timings}` :
      feeVal !== null ?
      `${shiftTitle} (₹${feeVal}/mo)` :
      shiftTitle;
    summaries.push(summaryText);
    const range = computeShiftTimeRange(start, end);
    options.push({
      id: cleanText(docSnap.id),
      shiftName: shiftTitle,
      startTime: start,
      endTime: end,
      timings,
      monthlyFee: feeVal,
      billingCycleDays,
      startMinutes: range ? range.startMinutes : null,
      endMinutes: range ? range.endMinutes : null,
      crossesMidnight: range ? range.crossesMidnight : false,
    });
  }

  options.sort((a, b) => a.shiftName.toLowerCase().localeCompare(b.shiftName.toLowerCase()));
  return {summaries, options, minFee};
}

function buildRoomAndSeatInventory({
  roomDocs = [],
  seatDocs = [],
  assignmentDocs = [],
  shiftOptions = [],
}) {
  const assignmentsBySeat = new Map();
  for (const docSnap of assignmentDocs || []) {
    const d =
      (docSnap && typeof docSnap.data === "function" ? docSnap.data() : docSnap) ||
      {};
    if (d.isActive === false) continue;
    const seatId = cleanText(d.seatId);
    if (!seatId) continue;
    const list = assignmentsBySeat.get(seatId) || [];
    const sMin = readInt(d.startMinutes, -1);
    const eMin = readInt(d.endMinutes, -1);
    const validRange =
      sMin >= 0 && eMin >= 0 && sMin !== eMin ?
        {
          startMinutes: sMin,
          endMinutes: eMin,
          crossesMidnight: d.crossesMidnight === true || eMin <= sMin,
        } :
        null;
    list.push({
      shiftId: cleanText(d.shiftId),
      range: validRange,
    });
    assignmentsBySeat.set(seatId, list);
  }

  const roomMap = new Map();
  for (const docSnap of roomDocs || []) {
    const r =
      (docSnap && typeof docSnap.data === "function" ? docSnap.data() : docSnap) ||
      {};
    const id = cleanText(docSnap.id) || cleanText(r.id);
    if (!id) continue;
    const roomName = sanitizeShortText(r.roomName, 80) || "Hall";
    const roomCode = sanitizeShortText(r.roomCode, 16).toUpperCase();
    roomMap.set(id, {
      id,
      roomName,
      roomCode,
      declaredTotalSeats: Math.max(0, readInt(r.totalSeats, 0)),
      declaredVacantSeats: Math.max(0, readInt(r.vacantSeats, 0)),
      seatDocsCount: 0,
      physicallyVacantCount: 0,
      seatCountForShifts: {},
    });
  }

  const vacantSeats = [];
  for (const docSnap of seatDocs || []) {
    const s =
      (docSnap && typeof docSnap.data === "function" ? docSnap.data() : docSnap) ||
      {};
    if (s.isActive === false) continue;
    const seatDocId = cleanText(docSnap.id) || cleanText(s.id);
    if (!seatDocId) continue;
    const roomId = cleanText(s.roomId);
    const roomEntry = roomMap.get(roomId);
    const roomName =
      sanitizeShortText(s.roomName, 80) ||
      (roomEntry ? roomEntry.roomName : "") ||
      "Main Hall";
    const seatNumber = seatDisplayNumber(seatDocId, s);
    const seatNo = Math.max(0, readInt(s.seatNo !== undefined ? s.seatNo : s.sheetNo, 0));

    if (roomEntry) {
      roomEntry.seatDocsCount += 1;
    }

    const activeList = assignmentsBySeat.get(seatDocId) || [];
    const unresolvedLegacy =
      activeList.length === 0 && hasUnresolvedLegacyOccupancy(s);
    if (unresolvedLegacy) {
      continue;
    }

    const physicallyEmpty = activeList.length === 0;
    if (physicallyEmpty && roomEntry) {
      roomEntry.physicallyVacantCount += 1;
    }

    const availableShiftIds = [];
    for (const shift of shiftOptions || []) {
      const sRange =
        shift.startMinutes !== null &&
        shift.startMinutes !== undefined &&
        shift.endMinutes !== null &&
        shift.endMinutes !== undefined ?
          {
            startMinutes: shift.startMinutes,
            endMinutes: shift.endMinutes,
            crossesMidnight: shift.crossesMidnight === true,
          } :
          null;
      const conflict = activeList.some((a) => {
        if (a.shiftId && a.shiftId === shift.id) return true;
        if (a.range && sRange && shiftRangesOverlap(a.range, sRange)) {
          return true;
        }
        return false;
      });
      if (!conflict) {
        availableShiftIds.push(shift.id);
        if (roomEntry) {
          roomEntry.seatCountForShifts[shift.id] =
            (roomEntry.seatCountForShifts[shift.id] || 0) + 1;
        }
      }
    }

    if ((shiftOptions || []).length === 0 && !physicallyEmpty) {
      continue;
    }
    if ((shiftOptions || []).length > 0 && availableShiftIds.length === 0) {
      continue;
    }

    vacantSeats.push({
      seatDocId,
      seatNumber,
      seatNo,
      roomId,
      roomName,
      availableShiftIds,
      physicallyEmpty,
    });
  }

  vacantSeats.sort((a, b) => {
    const byRoom = a.roomName.toLowerCase().localeCompare(b.roomName.toLowerCase());
    if (byRoom !== 0) return byRoom;
    if (a.seatNo !== b.seatNo) return a.seatNo - b.seatNo;
    return a.seatNumber.toLowerCase().localeCompare(b.seatNumber.toLowerCase());
  });

  const roomOptions = Array.from(roomMap.values())
      .map((entry) => ({
        id: entry.id,
        roomName: entry.roomName,
        roomCode: entry.roomCode,
        totalSeats:
          entry.seatDocsCount > 0 ? entry.seatDocsCount : entry.declaredTotalSeats,
        vacantSeats:
          entry.seatDocsCount > 0 ?
            entry.physicallyVacantCount :
            entry.declaredVacantSeats,
        seatCountForShifts: entry.seatCountForShifts,
      }))
      .sort((a, b) => a.roomName.toLowerCase().localeCompare(b.roomName.toLowerCase()));

  return {roomOptions, vacantSeats};
}

async function defaultUploadPhotoToStorage({
  folderPath,
  photoBase64,
  errorSubject = "photo",
}) {
  const cleanB64 = cleanText(photoBase64).replace(/^data:image\/[a-zA-Z+]+;base64,/, "");
  if (!cleanB64) return "";
  let buffer;
  try {
    buffer = Buffer.from(cleanB64, "base64");
  } catch (_) {
    throw new HttpsError("invalid-argument", `Invalid ${errorSubject} data.`);
  }
  if (!buffer || buffer.length === 0) {
    throw new HttpsError("invalid-argument", `Selected ${errorSubject} is empty.`);
  }
  if (buffer.length > 380 * 1024) {
    throw new HttpsError(
        "invalid-argument",
        `Selected ${errorSubject} is too large. Please choose a smaller photo.`,
    );
  }
  const isJpeg = buffer.length >= 2 && buffer[0] === 0xff && buffer[1] === 0xd8;
  const isPng =
    buffer.length >= 4 &&
    buffer[0] === 0x89 &&
    buffer[1] === 0x50 &&
    buffer[2] === 0x4e &&
    buffer[3] === 0x47;
  if (!isJpeg && !isPng) {
    throw new HttpsError(
        "invalid-argument",
        "Unsupported photo format. Please select a JPEG or PNG photo.",
    );
  }

  const ext = isPng ? "png" : "jpg";
  const contentType = isPng ? "image/png" : "image/jpeg";
  const fallbackBucket =
    cleanText(process.env.FIREBASE_STORAGE_BUCKET) ||
    "my123-99994.firebasestorage.app";
  let bucket;
  try {
    bucket = getStorage().bucket();
    if (!bucket || !bucket.name) {
      bucket = getStorage().bucket(fallbackBucket);
    }
  } catch (_) {
    bucket = getStorage().bucket(fallbackBucket);
  }
  const filePath = `${folderPath}.${ext}`;
  const downloadToken = crypto.randomUUID();
  const file = bucket.file(filePath);
  await file.save(buffer, {
    resumable: false,
    contentType,
    metadata: {
      cacheControl: "public, max-age=31536000",
      metadata: {
        firebaseStorageDownloadTokens: downloadToken,
      },
    },
  });
  return `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/${encodeURIComponent(filePath)}?alt=media&token=${downloadToken}`;
}

async function defaultUploadJoinRequestPhoto({
  studentUid,
  requestId,
  photoBase64,
}) {
  return defaultUploadPhotoToStorage({
    folderPath: `student_join_photos/${studentUid}/${requestId}`,
    photoBase64,
    errorSubject: "student photo",
  });
}

async function defaultUploadLibraryPhoto({
  ownerUid,
  photoId,
  photoBase64,
}) {
  return defaultUploadPhotoToStorage({
    folderPath: `library_listing_photos/${ownerUid}/${photoId}`,
    photoBase64,
    errorSubject: "library photo",
  });
}

async function safePatchPublicVisibility(firestore, publicId, patch) {
  try {
    const ref = firestore.doc(`public_libraries/${publicId}`);
    if (typeof ref.set === "function") {
      await ref.set(patch, {merge: true});
    }
  } catch (_) {
    // Non-fatal self-healing write for public visibility index.
  }
}

async function assertVerifiedOwner({firestore, firebaseAuth, request}) {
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
  await assertOwnerNotBlocked(firestore, ownerUid);
  return ownerUid;
}

function createManageStudentAppDirectoryHandler({
  firestore,
  firebaseAuth,
  uploadLibraryPhoto = defaultUploadLibraryPhoto,
  now = Date.now,
}) {
  return async (request) => {
    const ownerUid = await assertVerifiedOwner({
      firestore,
      firebaseAuth,
      request,
    });

    const data = (request && request.data) || {};
    const action = cleanText(data.action);
    const nowMs = now();
    const libPath = `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
    const publicId = derivePublicLibraryId(ownerUid);

    if (action === "getSetup") {
      const [
        subSnap,
        userSnap,
        profileSnap,
        libSnap,
        configSnap,
        attSettingsSnap,
        statsSnap,
        shiftsSnap,
        roomsSnap,
        seatsSnap,
        assignmentsSnap,
        publicSnap,
      ] = await Promise.all([
        firestore.doc(`users/${ownerUid}/subscription/current`).get(),
        firestore.doc(`users/${ownerUid}`).get(),
        firestore.doc(`users/${ownerUid}/profile/main`).get(),
        firestore.doc(libPath).get(),
        firestore.doc(`${libPath}/student_app_config/listing`).get(),
        firestore.doc(`${libPath}/attendance_settings/config`).get(),
        firestore.doc(`${libPath}/dashboard_stats/current`).get(),
        firestore
            .collection(`${libPath}/shifts`)
            .where("isActive", "==", true)
            .get(),
        firestore.collection(`${libPath}/rooms`).get(),
        firestore.collection(`${libPath}/seats`).get(),
        firestore
            .collection(`${libPath}/seat_assignments`)
            .where("isActive", "==", true)
            .get(),
        firestore.doc(`public_libraries/${publicId}`).get(),
      ]);

      const subData = subSnap.data() || {};
      const subPlanId = cleanText(subData.planId);
      const planSnap = subPlanId ?
        await firestore.doc(`plans/${subPlanId}`).get() :
        null;
      const entitlement = resolveStudentAppEntitlement({
        subData,
        planData: planSnap && planSnap.exists ? planSnap.data() : null,
        nowMs,
      });

      const userData = userSnap.data() || {};
      const profData = profileSnap.data() || {};
      const libData = libSnap.data() || {};
      const cfgData = configSnap.data() || {};
      const attData = attSettingsSnap.data() || {};
      const statsData = statsSnap.data() || {};
      const {summaries, options, minFee} = buildShiftSummaries(
          shiftsSnap.docs || [],
      );
      const {roomOptions, vacantSeats} = buildRoomAndSeatInventory({
        roomDocs: roomsSnap.docs || [],
        seatDocs: seatsSnap.docs || [],
        assignmentDocs: assignmentsSnap.docs || [],
        shiftOptions: options,
      });
      const prefill = resolveOwnerPrefill({
        cfgData,
        libData,
        profData,
        userData,
      });

      const rawLat =
        cfgData.lat !== undefined && cfgData.lat !== null ?
          cfgData.lat :
          attData.libraryLat;
      const rawLng =
        cfgData.lng !== undefined && cfgData.lng !== null ?
          cfgData.lng :
          attData.libraryLng;

      const isPublished = cfgData.isPublished === true;
      const shareShifts = cfgData.shareShifts !== false;
      const shareRooms = cfgData.shareRooms !== false;
      const effectiveVisible = isPublished && entitlement.canAccessStudentApp;
      if (publicSnap.exists && (publicSnap.data() || {}).searchVisible !== effectiveVisible) {
        await safePatchPublicVisibility(firestore, publicId, {
          searchVisible: effectiveVisible,
          studentAppAllowed: entitlement.planIncludesStudentApp,
          subscriptionStatus: entitlement.subscriptionStatus,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }

      const configuredFee =
        cfgData.monthlyFee !== undefined && cfgData.monthlyFee !== null ?
          readInt(cfgData.monthlyFee, 0) :
          0;
      const effectiveStartingFee = configuredFee > 0 ? configuredFee : minFee;

      return {
        publicLibraryId: publicId,
        subscriptionActive: entitlement.subscriptionActive,
        planIncludesStudentApp: entitlement.planIncludesStudentApp,
        effectiveVisibleInStudentApp: effectiveVisible,
        planId: entitlement.planId,
        planName: entitlement.planName,
        subscriptionStatus: entitlement.subscriptionStatus,
        subscriptionEndDate: entitlement.subscriptionEndDate,
        isPublished,
        shareShifts,
        shareRooms,
        acceptingJoinRequests: cfgData.acceptingJoinRequests !== false,
        showLiveSeatAvailability: cfgData.showLiveSeatAvailability !== false,
        name: prefill.name,
        description: cleanText(cfgData.description),
        address: prefill.address,
        city: prefill.city,
        state: prefill.state,
        pincode: prefill.pincode,
        contactPhone: prefill.contactPhone,
        timings: cleanText(cfgData.timings) || "6:00 AM – 10:00 PM",
        monthlyFee: effectiveStartingFee,
        lat: rawLat !== undefined && rawLat !== null ? readFiniteNumber(rawLat, 0) || null : null,
        lng: rawLng !== undefined && rawLng !== null ? readFiniteNumber(rawLng, 0) || null : null,
        facilities: Array.isArray(cfgData.facilities) ?
          sanitizeFacilities(cfgData.facilities) :
          [],
        ...readStoredLibraryPhotos(cfgData),
        shifts: summaries,
        shiftOptions: options,
        roomOptions,
        vacantSeatsCount: vacantSeats.length,
        totalSeats: readInt(statsData.totalSeats, 0),
        availableSeats: readInt(statsData.availableSeats, 0),
        libraryCode: prefill.libraryCode,
      };
    }

    if (action === "listJoinRequests") {
      const snap = await firestore
          .collection("library_join_requests")
          .where("ownerUid", "==", ownerUid)
          .get();
      const rawDocs = (snap.docs || []).filter(
          (docSnap) =>
            cleanText((docSnap.data() || {}).status).toLowerCase() !== "cancelled",
      );
      const hasPendingClaims = rawDocs.some((docSnap) => {
        const d = docSnap.data() || {};
        return (
          cleanText(d.requestType).toLowerCase() === "seat_claim" &&
          (cleanText(d.status).toLowerCase() || "pending") === "pending"
        );
      });

      let activeStudents = [];
      const linkedStudentIds = new Set();
      if (hasPendingClaims) {
        const [studentsSnap, linksSnap] = await Promise.all([
          firestore.collection(`${libPath}/students`).get(),
          firestore.collection(`${libPath}/student_app_links`).get(),
        ]);
        for (const linkDoc of linksSnap.docs || []) {
          const ld = linkDoc.data() || {};
          if (cleanText(ld.studentAuthUid)) {
            linkedStudentIds.add(linkDoc.id);
          }
        }
        activeStudents = (studentsSnap.docs || [])
            .map((doc) => ({id: doc.id, ...(doc.data() || {})}))
            .filter((s) => s.isDeleted !== true);
      }

      const rows = rawDocs
          .map((docSnap) => {
            const d = docSnap.data() || {};
            const status = cleanText(d.status) || "pending";
            const reqMs = toUtcMillis(d.requestedAt) || toUtcMillis(d.createdAt) || nowMs;
            const requestedFee =
              d.requestedFee !== undefined && d.requestedFee !== null ?
                readInt(d.requestedFee, 0) || null :
                null;
            const requestType = cleanText(d.requestType) || "new_admission";
            const claimVerification =
              requestType === "seat_claim" && status.toLowerCase() === "pending" ?
                evaluateSeatClaimMatch({
                  claim: d,
                  activeStudents,
                  linkedStudentIds,
                }) :
                {
                  claimMatchLevel: "none",
                  matchedStudentDocId: "",
                  matchedStudentName: "",
                  matchedStudentCode: "",
                  matchedSeatNumber: "",
                  matchedRoomName: "",
                  matchedPhoneHint: "",
                  matchedFields: [],
                };
            return {
              id: docSnap.id,
              publicLibraryId: cleanText(d.publicLibraryId),
              requestType,
              studentUid: cleanText(d.studentUid),
              globalStudentCode: cleanText(d.globalStudentCode),
              studentEmail: cleanText(d.studentEmail),
              studentName: cleanText(d.studentName),
              studentPhone: cleanText(d.studentPhone),
              fatherName: cleanText(d.fatherName),
              address: cleanText(d.address),
              gender: cleanText(d.gender),
              studentPhotoUrl: cleanText(d.studentPhotoUrl),
              claimedStudentCode: cleanText(d.claimedStudentCode),
              claimedSeatNumber: cleanText(d.claimedSeatNumber),
              requestedShiftId: cleanText(d.requestedShiftId),
              requestedShift: cleanText(d.requestedShift) || "Any Shift",
              requestedFee,
              requestedBillingCycleDays: readInt(d.requestedBillingCycleDays, 30) || 30,
              requestedRoomId: cleanText(d.requestedRoomId),
              requestedRoomName: cleanText(d.requestedRoomName),
              requestedSeatDocId: cleanText(d.requestedSeatDocId),
              requestedSeatNumber: cleanText(d.requestedSeatNumber),
              status,
              notes: cleanText(d.notes),
              ownerNote: cleanText(d.ownerNote),
              requestedAt: new Date(reqMs).toISOString(),
              assignedStudentDocId: cleanText(d.assignedStudentDocId),
              assignedStudentCode: cleanText(d.assignedStudentCode),
              assignedSeatNumber: cleanText(d.assignedSeatNumber),
              assignedRoomName: cleanText(d.assignedRoomName),
              ...claimVerification,
              _sortMs: reqMs,
            };
          })
          .sort((a, b) => b._sortMs - a._sortMs)
          .map(({_sortMs, ...rest}) => rest);
      return {requests: rows};
    }

    const subSnap = await firestore
        .doc(`users/${ownerUid}/subscription/current`)
        .get();
    const subData = subSnap.data() || {};
    const subPlanId = cleanText(subData.planId);
    const planSnap = subPlanId ?
      await firestore.doc(`plans/${subPlanId}`).get() :
      null;
    const entitlement = resolveStudentAppEntitlement({
      subData,
      planData: planSnap && planSnap.exists ? planSnap.data() : null,
      nowMs,
    });
    if (!entitlement.subscriptionActive) {
      throw new HttpsError(
          "failed-precondition",
          "Your subscription has expired. Renew your plan to publish or manage Student App admissions.",
      );
    }
    if (!entitlement.planIncludesStudentApp) {
      throw new HttpsError(
          "failed-precondition",
          `Suneha Student App listing is not included in ${entitlement.planName}. Please upgrade your plan.`,
      );
    }

    if (action === "uploadLibraryPhoto") {
      const photoBase64 = cleanText(data.photoBase64);
      if (!photoBase64) {
        throw new HttpsError(
            "invalid-argument",
            "Please select a library photo to upload.",
        );
      }
      const photoUrl = await uploadLibraryPhoto({
        ownerUid,
        photoId: `${nowMs}_${crypto.randomUUID().slice(0, 8)}`,
        photoBase64,
      });
      return {photoUrl};
    }

    if (action === "saveListing") {
      const isPublished = data.isPublished === true;
      const shareShifts = data.shareShifts !== false;
      const shareRooms = data.shareRooms !== false;
      const acceptingJoinRequests =
        isPublished && data.acceptingJoinRequests !== false;
      const showLiveSeatAvailability = data.showLiveSeatAvailability !== false;

      const libraryName = sanitizeShortText(data.name, 120);
      const description = sanitizeShortText(data.description, 500);
      const address = sanitizeShortText(data.address, 240);
      const city = sanitizeShortText(data.city, 80);
      const state = sanitizeShortText(data.state, 80);
      const pincode = sanitizeShortText(data.pincode, 12);
      const contactPhone = sanitizeShortText(data.contactPhone, 24);
      const timings = sanitizeShortText(data.timings, 80) || "6:00 AM – 10:00 PM";
      const facilities = sanitizeFacilities(data.facilities);
      const photos = sanitizeLibraryPhotoUrls(data.photoUrls, data.coverPhotoUrl);
      const coords = sanitizeCoordinates(data.lat, data.lng);
      const monthlyFeeRaw = data.monthlyFee;
      const parsedManualFee =
        monthlyFeeRaw === undefined ||
        monthlyFeeRaw === null ||
        String(monthlyFeeRaw).trim() === "" ?
          null :
          Math.max(0, readInt(monthlyFeeRaw, 0));

      if (isPublished && libraryName.length < 2) {
        throw new HttpsError(
            "invalid-argument",
            "Enter your Library Name before publishing to Student App.",
        );
      }
      if (isPublished && city.length < 2) {
        throw new HttpsError(
            "invalid-argument",
            "Enter your City so nearby students can find your library.",
        );
      }
      if (pincode && !/^[0-9]{4,10}$/.test(pincode)) {
        throw new HttpsError(
            "invalid-argument",
            "PIN code must contain 4 to 10 digits.",
        );
      }

      const requestedCode = normalizeAndValidateLibraryCode(data.libraryCode);

      const [userSnap, profileSnap, libSnap, configSnap, statsSnap, shiftsSnap, roomsSnap, seatsSnap, assignmentsSnap] =
        await Promise.all([
          firestore.doc(`users/${ownerUid}`).get(),
          firestore.doc(`users/${ownerUid}/profile/main`).get(),
          firestore.doc(libPath).get(),
          firestore.doc(`${libPath}/student_app_config/listing`).get(),
          firestore.doc(`${libPath}/dashboard_stats/current`).get(),
          firestore
              .collection(`${libPath}/shifts`)
              .where("isActive", "==", true)
              .get(),
          firestore.collection(`${libPath}/rooms`).get(),
          firestore.collection(`${libPath}/seats`).get(),
          firestore
              .collection(`${libPath}/seat_assignments`)
              .where("isActive", "==", true)
              .get(),
        ]);

      const userData = userSnap.data() || {};
      const profData = profileSnap.data() || {};
      const libData = libSnap.data() || {};
      const existingCfgData = configSnap.data() || {};
      const statsData = statsSnap.data() || {};
      const {summaries, options, minFee} = buildShiftSummaries(shiftsSnap.docs || []);
      const {roomOptions} = buildRoomAndSeatInventory({
        roomDocs: roomsSnap.docs || [],
        seatDocs: seatsSnap.docs || [],
        assignmentDocs: assignmentsSnap.docs || [],
        shiftOptions: options,
      });
      const currentCode = resolveEffectiveLibraryCode({
        cfgData: existingCfgData,
        libData,
        profData,
        userData,
      });
      const libraryCode = requestedCode ?
        requestedCode.libraryCode :
        currentCode;
      const libraryCodeLower = libraryCode.toLowerCase();

      const totalSeats = showLiveSeatAvailability ?
        Math.max(0, readInt(statsData.totalSeats, 0)) :
        null;
      const availableSeats = showLiveSeatAvailability ?
        Math.max(0, readInt(statsData.availableSeats, 0)) :
        null;
      const resolvedMonthlyFee =
        parsedManualFee !== null && parsedManualFee > 0 ?
          parsedManualFee :
          shareShifts && minFee !== null ?
            minFee :
            parsedManualFee;

      const userRef = firestore.doc(`users/${ownerUid}`);
      const profileRef = firestore.doc(`users/${ownerUid}/profile/main`);
      const libDocRef = firestore.doc(libPath);
      const configRef = firestore.doc(`${libPath}/student_app_config/listing`);
      const publicRef = firestore.doc(`public_libraries/${publicId}`);
      const ownerMapRef = firestore.doc(`public_library_owners/${publicId}`);

      const sharedFields = {
        publicId,
        libraryCode,
        libraryCodeLower,
        isPublished,
        shareShifts,
        shareRooms,
        searchVisible: isPublished && entitlement.canAccessStudentApp,
        studentAppAllowed: entitlement.planIncludesStudentApp,
        subscriptionStatus: entitlement.subscriptionStatus,
        acceptingJoinRequests,
        showLiveSeatAvailability,
        name: libraryName,
        description,
        address,
        city,
        state,
        pincode,
        contactPhone,
        timings,
        facilities,
        coverPhotoUrl: photos.coverPhotoUrl,
        photoUrls: photos.photoUrls,
        shifts: shareShifts ? summaries : [],
        shiftOptions: shareShifts ? options : [],
        roomOptions: shareRooms ? roomOptions : [],
        monthlyFee: resolvedMonthlyFee,
        lat: coords.lat,
        lng: coords.lng,
        totalSeats,
        availableSeats,
        updatedAt: FieldValue.serverTimestamp(),
      };

      await firestore.runTransaction(async (transaction) => {
        const applyCodeIndexWrites = await prepareLibraryCodeReservation({
          transaction,
          firestore,
          ownerUid,
          previousCode: currentCode,
          nextCode: libraryCode,
          ownedCodes: [
            currentCode,
            userData.username,
            userData.userId,
            profData.username,
            profData.userId,
            libData.username,
            libData.userId,
            existingCfgData.libraryCode,
          ],
        });
        applyCodeIndexWrites();
        transaction.set(configRef, sharedFields, {merge: true});
        transaction.set(publicRef, sharedFields, {merge: true});
        transaction.set(
            ownerMapRef,
            {
              publicId,
              ownerUid,
              libraryId: DEFAULT_LIBRARY_ID,
              libraryCode,
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
        if (requestedCode) {
          const identityPatch = {
            libraryCode,
            libraryCodeLower,
            updatedAt: FieldValue.serverTimestamp(),
          };
          transaction.set(libDocRef, identityPatch, {merge: true});
          transaction.set(profileRef, identityPatch, {merge: true});
          transaction.set(userRef, identityPatch, {merge: true});
        }
      });

      if (libraryCode !== currentCode || libraryName !== cleanText(existingCfgData.name)) {
        await syncLinkedStudentsLibraryIdentity({
          firestore,
          ownerUid,
          libraryCode,
          libraryName,
        });
      }

      return {
        saved: true,
        publicLibraryId: publicId,
        libraryCode,
        isPublished,
        shareShifts,
        shareRooms,
        acceptingJoinRequests,
      };
    }

    if (action === "approveJoinRequest") {
      const requestId = cleanText(data.requestId);
      const studentId = cleanText(data.studentId);
      if (!requestId || !studentId) {
        throw new HttpsError(
            "invalid-argument",
            "Request ID and admitted Student ID are required.",
        );
      }

      const reqRef = firestore.doc(`library_join_requests/${requestId}`);
      const studentRef = firestore.doc(`${libPath}/students/${studentId}`);
      const appLinkRef = firestore.doc(
          `${libPath}/student_app_links/${studentId}`,
      );
      const ownerProfileRef = firestore.doc(`users/${ownerUid}/profile/main`);
      const libRef = firestore.doc(libPath);
      const publicRef = firestore.doc(`public_libraries/${publicId}`);
      const statsRef = firestore.doc(`${libPath}/dashboard_stats/current`);

      return firestore.runTransaction(async (transaction) => {
        const [
          reqSnap,
          studentSnap,
          appLinkSnap,
          ownerProfSnap,
          libSnap,
          publicSnap,
          statsSnap,
        ] = await Promise.all([
          transaction.get(reqRef),
          transaction.get(studentRef),
          transaction.get(appLinkRef),
          transaction.get(ownerProfileRef),
          transaction.get(libRef),
          transaction.get(publicRef),
          transaction.get(statsRef),
        ]);

        if (!reqSnap.exists) {
          throw new HttpsError("not-found", "Join request not found.");
        }
        const reqData = reqSnap.data() || {};
        if (cleanText(reqData.ownerUid) !== ownerUid) {
          throw new HttpsError(
              "permission-denied",
              "You cannot manage join requests of another library.",
          );
        }

        const currentStatus = cleanText(reqData.status).toLowerCase();
        if (
          currentStatus === "approved" &&
          cleanText(reqData.assignedStudentDocId) === studentId
        ) {
          return {
            approved: true,
            requestId,
            studentId,
            studentCode: cleanText(reqData.assignedStudentCode),
          };
        }
        if (currentStatus !== "pending") {
          throw new HttpsError(
              "failed-precondition",
              `Join request is already ${currentStatus || "processed"}.`,
          );
        }

        const studentUid = cleanText(reqData.studentUid);
        const profileRef = firestore.doc(`student_profiles/${studentUid}`);
        const profileSnap = await transaction.get(profileRef);
        if (!profileSnap.exists) {
          throw new HttpsError(
              "not-found",
              "Student App profile no longer exists.",
          );
        }

        const libData = libSnap.data() || {};
        const ownerProfData = ownerProfSnap.data() || {};
        const libraryName =
          cleanText(libData.libraryName) ||
          cleanText(ownerProfData.libraryName) ||
          cleanText(reqData.libraryName) ||
          "Suneha Library";
        const libraryCode =
          cleanText(libData.libraryCode) ||
          cleanText(ownerProfData.libraryCode) ||
          cleanText(ownerProfData.username) ||
          cleanText(libData.username) ||
          cleanText(reqData.libraryCode) ||
          DEFAULT_LIBRARY_ID;

        const linkedSummary = applySeatStudentLinkWrites({
          transaction,
          profileRef,
          profileData: profileSnap.data() || {},
          appLinkRef,
          appLinkSnap,
          studentSnap,
          ownerUid,
          libraryId: DEFAULT_LIBRARY_ID,
          libraryCode,
          libraryName,
          studentId,
          studentUid,
          deviceIdHash: cleanText(reqData.requestDeviceIdHash),
          deviceLabel: cleanText(reqData.requestDeviceLabel),
        });

        const existingStudentData = studentSnap.data() || {};
        const reqPhotoUrl = cleanText(reqData.studentPhotoUrl);
        if (reqPhotoUrl && !cleanText(existingStudentData.photoUrl)) {
          transaction.set(
              studentRef,
              {
                photoUrl: reqPhotoUrl,
                updatedAt: FieldValue.serverTimestamp(),
              },
              {merge: true},
          );
        }

        transaction.set(
            reqRef,
            {
              status: "approved",
              assignedStudentDocId: studentId,
              assignedStudentCode: linkedSummary.linkedLibraryStudentCode,
              assignedSeatNumber: linkedSummary.seatId,
              assignedRoomName: linkedSummary.roomName,
              resolvedAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );

        if (
          publicSnap.exists &&
          (publicSnap.data() || {}).showLiveSeatAvailability === true &&
          statsSnap.exists
        ) {
          const statsData = statsSnap.data() || {};
          transaction.set(
              publicRef,
              {
                totalSeats: Math.max(0, readInt(statsData.totalSeats, 0)),
                availableSeats: Math.max(0, readInt(statsData.availableSeats, 0)),
                updatedAt: FieldValue.serverTimestamp(),
              },
              {merge: true},
          );
        }

        return {
          approved: true,
          requestId,
          studentId,
          studentCode: linkedSummary.linkedLibraryStudentCode,
          seatNumber: linkedSummary.seatId,
        };
      });
    }

    if (action === "rejectJoinRequest") {
      const requestId = cleanText(data.requestId);
      const ownerNote = sanitizeShortText(data.ownerNote, 240);
      if (!requestId) {
        throw new HttpsError("invalid-argument", "Request ID is required.");
      }

      const reqRef = firestore.doc(`library_join_requests/${requestId}`);
      return firestore.runTransaction(async (transaction) => {
        const reqSnap = await transaction.get(reqRef);
        if (!reqSnap.exists) {
          throw new HttpsError("not-found", "Join request not found.");
        }
        const reqData = reqSnap.data() || {};
        if (cleanText(reqData.ownerUid) !== ownerUid) {
          throw new HttpsError(
              "permission-denied",
              "You cannot manage join requests of another library.",
          );
        }
        if (cleanText(reqData.status).toLowerCase() !== "pending") {
          throw new HttpsError(
              "failed-precondition",
              "Only pending join requests can be rejected.",
          );
        }

        transaction.set(
            reqRef,
            {
              status: "rejected",
              ownerNote,
              resolvedAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
        return {rejected: true, requestId};
      });
    }

    if (action === "resetStudentDevice") {
      const studentId = cleanText(data.studentId);
      if (!studentId) {
        throw new HttpsError("invalid-argument", "Student ID is required.");
      }

      const appLinkRef = firestore.doc(
          `${libPath}/student_app_links/${studentId}`,
      );
      return firestore.runTransaction(async (transaction) => {
        const linkSnap = await transaction.get(appLinkRef);
        if (!linkSnap.exists || !cleanText((linkSnap.data() || {}).studentAuthUid)) {
          throw new HttpsError(
              "not-found",
              "This student is not currently linked to Suneha Student App.",
          );
        }
        transaction.set(
            appLinkRef,
            {
              boundDeviceIdHash: FieldValue.delete(),
              boundDeviceLabel: FieldValue.delete(),
              deviceBoundAt: FieldValue.delete(),
              deviceResetAt: FieldValue.serverTimestamp(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
        return {reset: true, studentId};
      });
    }

    throw new HttpsError("invalid-argument", "Unsupported directory action.");
  };
}

function createStudentLibraryDirectoryHandler({
  firestore,
  uploadPhoto = defaultUploadJoinRequestPhoto,
  now = Date.now,
}) {
  return async (request) => {
    const data = (request && request.data) || {};
    const action = cleanText(data.action);
    const nowMs = now();

    if (action === "getLibraryDetails") {
      const publicLibraryId = cleanText(data.publicLibraryId);
      if (!publicLibraryId) {
        throw new HttpsError("invalid-argument", "Library ID is required.");
      }

      const studentLat =
        data.studentLat !== undefined && data.studentLat !== null ?
          readFiniteNumber(data.studentLat, NaN) :
          NaN;
      const studentLng =
        data.studentLng !== undefined && data.studentLng !== null ?
          readFiniteNumber(data.studentLng, NaN) :
          NaN;
      const hasStudentGps =
        Number.isFinite(studentLat) &&
        Number.isFinite(studentLng) &&
        studentLat >= -90 &&
        studentLat <= 90 &&
        studentLng >= -180 &&
        studentLng <= 180;

      const [pubSnap, ownerMapSnap] = await Promise.all([
        firestore.doc(`public_libraries/${publicLibraryId}`).get(),
        firestore.doc(`public_library_owners/${publicLibraryId}`).get(),
      ]);
      if (!pubSnap.exists || !ownerMapSnap.exists) {
        throw new HttpsError("not-found", "Library listing not found.");
      }

      const pub = pubSnap.data() || {};
      if (pub.isPublished !== true) {
        throw new HttpsError(
            "failed-precondition",
            "This library is not currently published in Student App.",
        );
      }
      const ownerUid = cleanText((ownerMapSnap.data() || {}).ownerUid);
      if (!ownerUid) {
        throw new HttpsError("not-found", "Library owner record not found.");
      }

      const libPath = `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
      const [
        userSnap,
        subSnap,
        statsSnap,
        shiftsSnap,
        roomsSnap,
        seatsSnap,
        assignmentsSnap,
      ] = await Promise.all([
        firestore.doc(`users/${ownerUid}`).get(),
        firestore.doc(`users/${ownerUid}/subscription/current`).get(),
        firestore.doc(`${libPath}/dashboard_stats/current`).get(),
        firestore
            .collection(`${libPath}/shifts`)
            .where("isActive", "==", true)
            .get(),
        firestore.collection(`${libPath}/rooms`).get(),
        firestore.collection(`${libPath}/seats`).get(),
        firestore
            .collection(`${libPath}/seat_assignments`)
            .where("isActive", "==", true)
            .get(),
      ]);

      if (userSnap.exists && cleanText((userSnap.data() || {}).status) === "blocked") {
        await safePatchPublicVisibility(firestore, publicLibraryId, {
          searchVisible: false,
        });
        throw new HttpsError(
            "failed-precondition",
            "This library is temporarily unavailable.",
        );
      }

      const subData = subSnap.data() || {};
      const subPlanId = cleanText(subData.planId);
      const planSnap = subPlanId ?
        await firestore.doc(`plans/${subPlanId}`).get() :
        null;
      const entitlement = resolveStudentAppEntitlement({
        subData,
        planData: planSnap && planSnap.exists ? planSnap.data() : null,
        nowMs,
      });
      if (!entitlement.canAccessStudentApp) {
        await safePatchPublicVisibility(firestore, publicLibraryId, {
          searchVisible: false,
          studentAppAllowed: entitlement.planIncludesStudentApp,
          subscriptionStatus: entitlement.subscriptionStatus,
        });
        throw new HttpsError(
            "failed-precondition",
            "This library is temporarily unavailable.",
        );
      }

      const shareShifts = pub.shareShifts !== false;
      const shareRooms = pub.shareRooms !== false;
      const showSeats = pub.showLiveSeatAvailability !== false;

      const {summaries, options, minFee} = buildShiftSummaries(
          shiftsSnap.docs || [],
      );
      const {roomOptions, vacantSeats} = buildRoomAndSeatInventory({
        roomDocs: roomsSnap.docs || [],
        seatDocs: seatsSnap.docs || [],
        assignmentDocs: assignmentsSnap.docs || [],
        shiftOptions: options,
      });

      const statsData = statsSnap.exists ? statsSnap.data() || {} : {};
      const totalSeats = showSeats ?
        Math.max(
            0,
            readInt(
                statsSnap.exists ? statsData.totalSeats : pub.totalSeats,
                0,
            ),
        ) :
        null;
      const availableSeats = showSeats ?
        Math.max(
            0,
            readInt(
                statsSnap.exists ? statsData.availableSeats : pub.availableSeats,
                0,
            ),
        ) :
        null;

      const lat =
        pub.lat !== undefined && pub.lat !== null ?
          readFiniteNumber(pub.lat, NaN) :
          NaN;
      const lng =
        pub.lng !== undefined && pub.lng !== null ?
          readFiniteNumber(pub.lng, NaN) :
          NaN;
      const hasCoords =
        Number.isFinite(lat) &&
        Number.isFinite(lng) &&
        !(lat === 0 && lng === 0);
      const distanceKm =
        hasStudentGps && hasCoords ?
          Math.round(
              (haversineDistanceMeters(studentLat, studentLng, lat, lng) /
                1000) *
                100,
          ) / 100 :
          null;

      const configuredFee =
        pub.monthlyFee !== undefined && pub.monthlyFee !== null ?
          readInt(pub.monthlyFee, 0) :
          0;
      const resolvedMonthlyFee =
        configuredFee > 0 ?
          configuredFee :
          shareShifts && minFee !== null ?
            minFee :
            pub.monthlyFee !== undefined && pub.monthlyFee !== null ?
              readInt(pub.monthlyFee, 0) :
              null;

      return {
        library: {
          id: publicLibraryId,
          publicId: publicLibraryId,
          libraryCode: cleanText(pub.libraryCode),
          name: cleanText(pub.name) || "Suneha Library",
          description: cleanText(pub.description),
          address: cleanText(pub.address),
          city: cleanText(pub.city),
          state: cleanText(pub.state),
          pincode: cleanText(pub.pincode),
          contactPhone: cleanText(pub.contactPhone),
          timings: cleanText(pub.timings) || "6:00 AM – 10:00 PM",
          facilities: Array.isArray(pub.facilities) ? pub.facilities : [],
          ...readStoredLibraryPhotos(pub),
          shareShifts,
          shareRooms,
          shifts: shareShifts ? summaries : [],
          shiftOptions: shareShifts ? options : [],
          roomOptions: shareRooms ? roomOptions : [],
          vacantSeats: shareRooms ? vacantSeats : [],
          monthlyFee: resolvedMonthlyFee,
          lat: hasCoords ? lat : null,
          lng: hasCoords ? lng : null,
          distanceKm,
          totalSeats,
          availableSeats,
          acceptingJoinRequests: pub.acceptingJoinRequests !== false,
        },
      };
    }

    if (action === "searchLibraries") {
      const studentLat =
        data.studentLat !== undefined && data.studentLat !== null ?
          readFiniteNumber(data.studentLat, NaN) :
          NaN;
      const studentLng =
        data.studentLng !== undefined && data.studentLng !== null ?
          readFiniteNumber(data.studentLng, NaN) :
          NaN;
      const hasStudentGps =
        Number.isFinite(studentLat) &&
        Number.isFinite(studentLng) &&
        studentLat >= -90 &&
        studentLat <= 90 &&
        studentLng >= -180 &&
        studentLng <= 180;

      const rawQuery = sanitizeShortText(data.query, 100);
      const tokens = tokenizeQuery(rawQuery);
      const facilityFilter = sanitizeShortText(data.facility, 40).toLowerCase();
      const cityFilter = sanitizeShortText(data.city, 60).toLowerCase();
      const onlyAvailable = data.onlyAvailable === true;
      const maxFee =
        data.maxFee !== undefined && data.maxFee !== null ?
          readInt(data.maxFee, -1) :
          -1;
      const radiusKm =
        data.radiusKm !== undefined && data.radiusKm !== null ?
          readFiniteNumber(data.radiusKm, -1) :
          -1;
      const sortBy = cleanText(data.sortBy) || (hasStudentGps ? "nearest" : "relevance");

      const pubSnap = await firestore
          .collection("public_libraries")
          .where("isPublished", "==", true)
          .get();

      const docs = (pubSnap.docs || []).slice(0, 250);
      const planCache = new Map();
      const readPlan = (planId) => {
        if (!planId) return Promise.resolve(null);
        if (!planCache.has(planId)) {
          planCache.set(
              planId,
              firestore
                  .doc(`plans/${planId}`)
                  .get()
                  .then((snap) => (snap.exists ? snap.data() : null))
                  .catch(() => null),
          );
        }
        return planCache.get(planId);
      };

      const resolved = await Promise.all(
          docs.map(async (docSnap) => {
            const pub = docSnap.data() || {};
            const pubId = cleanText(pub.publicId) || docSnap.id;
            const ownerMapSnap = await firestore
                .doc(`public_library_owners/${pubId}`)
                .get();
            if (!ownerMapSnap.exists) return null;
            const ownerUid = cleanText((ownerMapSnap.data() || {}).ownerUid);
            if (!ownerUid) return null;

            const [userSnap, subSnap, statsSnap] = await Promise.all([
              firestore.doc(`users/${ownerUid}`).get(),
              firestore.doc(`users/${ownerUid}/subscription/current`).get(),
              firestore
                  .doc(`users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}/dashboard_stats/current`)
                  .get(),
            ]);

            if (userSnap.exists && cleanText((userSnap.data() || {}).status) === "blocked") {
              if (pub.searchVisible !== false) {
                await safePatchPublicVisibility(firestore, pubId, {
                  searchVisible: false,
                });
              }
              return null;
            }

            const subData = subSnap.data() || {};
            const planData = await readPlan(cleanText(subData.planId));
            const entitlement = resolveStudentAppEntitlement({
              subData,
              planData,
              nowMs,
            });

            if (!entitlement.canAccessStudentApp) {
              if (pub.searchVisible !== false) {
                await safePatchPublicVisibility(firestore, pubId, {
                  searchVisible: false,
                  studentAppAllowed: entitlement.planIncludesStudentApp,
                  subscriptionStatus: entitlement.subscriptionStatus,
                });
              }
              return null;
            }

            if (pub.searchVisible !== true) {
              await safePatchPublicVisibility(firestore, pubId, {
                searchVisible: true,
                studentAppAllowed: true,
                subscriptionStatus: entitlement.subscriptionStatus,
              });
            }

            const showSeats = pub.showLiveSeatAvailability !== false;
            const statsData = statsSnap.exists ? statsSnap.data() || {} : {};
            const totalSeats = showSeats ?
              Math.max(
                  0,
                  readInt(
                      statsSnap.exists ? statsData.totalSeats : pub.totalSeats,
                      0,
                  ),
              ) :
              null;
            const availableSeats = showSeats ?
              Math.max(
                  0,
                  readInt(
                      statsSnap.exists ?
                        statsData.availableSeats :
                        pub.availableSeats,
                      0,
                  ),
              ) :
              null;

            const lat =
              pub.lat !== undefined && pub.lat !== null ?
                readFiniteNumber(pub.lat, NaN) :
                NaN;
            const lng =
              pub.lng !== undefined && pub.lng !== null ?
                readFiniteNumber(pub.lng, NaN) :
                NaN;
            const hasCoords =
              Number.isFinite(lat) &&
              Number.isFinite(lng) &&
              !(lat === 0 && lng === 0);

            const distanceKm =
              hasStudentGps && hasCoords ?
                Math.round(
                    (haversineDistanceMeters(studentLat, studentLng, lat, lng) /
                      1000) *
                      100,
                ) / 100 :
                null;

            const score = scoreLibraryMatch(pub, tokens, rawQuery);
            if (score < 0) return null;

            const cityLower = cleanText(pub.city).toLowerCase();
            if (cityFilter && cityFilter !== "all" && cityLower !== cityFilter) {
              return null;
            }
            if (facilityFilter && facilityFilter !== "all") {
              const facList = Array.isArray(pub.facilities) ? pub.facilities : [];
              const hasFac = facList.some(
                  (f) => cleanText(f).toLowerCase() === facilityFilter,
              );
              if (!hasFac) return null;
            }
            if (hasStudentGps && radiusKm > 0) {
              if (distanceKm === null || distanceKm > radiusKm) return null;
            }
            const monthlyFee =
              pub.monthlyFee !== undefined && pub.monthlyFee !== null ?
                readInt(pub.monthlyFee, 0) :
                null;
            if (maxFee > 0 && monthlyFee !== null && monthlyFee > maxFee) {
              return null;
            }
            if (onlyAvailable && (availableSeats === null || availableSeats <= 0)) {
              return null;
            }

            const shareShifts = pub.shareShifts !== false;
            const shareRooms = pub.shareRooms !== false;
            return {
              id: pubId,
              publicId: pubId,
              libraryCode: cleanText(pub.libraryCode),
              name: cleanText(pub.name) || "Suneha Library",
              description: cleanText(pub.description),
              address: cleanText(pub.address),
              city: cleanText(pub.city),
              state: cleanText(pub.state),
              pincode: cleanText(pub.pincode),
              contactPhone: cleanText(pub.contactPhone),
              timings: cleanText(pub.timings) || "6:00 AM – 10:00 PM",
              facilities: Array.isArray(pub.facilities) ? pub.facilities : [],
              ...readStoredLibraryPhotos(pub),
              shareShifts,
              shareRooms,
              shifts: shareShifts && Array.isArray(pub.shifts) ? pub.shifts : [],
              shiftOptions:
                shareShifts && Array.isArray(pub.shiftOptions) ?
                  pub.shiftOptions :
                  [],
              roomOptions:
                shareRooms && Array.isArray(pub.roomOptions) ?
                  pub.roomOptions :
                  [],
              monthlyFee,
              lat: hasCoords ? lat : null,
              lng: hasCoords ? lng : null,
              distanceKm,
              totalSeats,
              availableSeats,
              acceptingJoinRequests: pub.acceptingJoinRequests !== false,
              _score: score + (availableSeats && availableSeats > 0 ? 5 : 0),
            };
          }),
      );

      const libraries = resolved.filter(Boolean);
      libraries.sort((a, b) => {
        if (sortBy === "fee_low") {
          const fa = a.monthlyFee != null ? a.monthlyFee : Number.MAX_SAFE_INTEGER;
          const fb = b.monthlyFee != null ? b.monthlyFee : Number.MAX_SAFE_INTEGER;
          if (fa !== fb) return fa - fb;
        } else if (sortBy === "seats_high") {
          const sa = a.availableSeats != null ? a.availableSeats : -1;
          const sb = b.availableSeats != null ? b.availableSeats : -1;
          if (sa !== sb) return sb - sa;
        } else if (sortBy === "relevance" && tokens.length > 0) {
          if (a._score !== b._score) return b._score - a._score;
        }
        if (a.distanceKm !== null && b.distanceKm !== null) {
          if (a.distanceKm !== b.distanceKm) return a.distanceKm - b.distanceKm;
        } else if (a.distanceKm !== null) {
          return -1;
        } else if (b.distanceKm !== null) {
          return 1;
        }
        if (a._score !== b._score) return b._score - a._score;
        return a.name.toLowerCase().localeCompare(b.name.toLowerCase());
      });

      return {
        libraries: libraries.map(({_score, ...rest}) => rest),
        totalPublished: libraries.length,
      };
    }

    const {studentUid, profileData} = await assertVerifiedStudentCaller({
      firestore,
      request,
    });

    if (action === "submitJoinRequest") {
      if (cleanText(profileData.linkedLibraryOwnerUid)) {
        throw new HttpsError(
            "failed-precondition",
            "You are already linked to a library seat. Disconnect first before requesting another library.",
        );
      }

      const publicLibraryId = cleanText(data.publicLibraryId);
      const studentName = sanitizeShortText(
          data.studentName || profileData.displayName,
          80,
      );
      const rawPhone = cleanText(data.studentPhone || profileData.phone);
      const phoneDigits = rawPhone.replace(/[^0-9+]/g, "");
      const fatherName = sanitizeShortText(data.fatherName, 80);
      const address = sanitizeShortText(data.address, 220);
      const rawGender = cleanText(data.gender);
      const gender =
        rawGender === "Female" || rawGender === "Male" ? rawGender : "";
      const requestedShiftIdInput = cleanText(data.requestedShiftId);
      const requestedShiftInput =
        sanitizeShortText(data.requestedShift, 80) || "Any Shift";
      const requestedRoomIdInput = cleanText(data.requestedRoomId);
      const requestedRoomNameInput = sanitizeShortText(
          data.requestedRoomName,
          80,
      );
      const requestedSeatDocIdInput = cleanText(data.requestedSeatDocId);
      const requestedSeatNumberInput = sanitizeShortText(
          data.requestedSeatNumber,
          40,
      );
      const notes = sanitizeShortText(data.notes, 280);
      const studentPhotoBase64 = cleanText(data.studentPhotoBase64);
      const rawStudentPhotoUrl = cleanText(data.studentPhotoUrl);

      if (!publicLibraryId) {
        throw new HttpsError("invalid-argument", "Select a library first.");
      }
      if (studentName.length < 2) {
        throw new HttpsError("invalid-argument", "Enter your full name.");
      }
      if (phoneDigits.length < 7 || phoneDigits.length > 16) {
        throw new HttpsError(
            "invalid-argument",
            "Enter a valid phone number so the library owner can contact you.",
        );
      }

      const existingSnap = await firestore
          .collection("library_join_requests")
          .where("studentUid", "==", studentUid)
          .get();

      let pendingCount = 0;
      for (const docSnap of existingSnap.docs || []) {
        const item = docSnap.data() || {};
        if (cleanText(item.status).toLowerCase() !== "pending") continue;
        pendingCount += 1;
        if (cleanText(item.publicLibraryId) === publicLibraryId) {
          throw new HttpsError(
              "already-exists",
              "Your join request for this library is already pending owner review.",
          );
        }
      }
      if (pendingCount >= 5) {
        throw new HttpsError(
            "resource-exhausted",
            "You can keep up to 5 pending join requests at a time.",
        );
      }

      const publicRef = firestore.doc(`public_libraries/${publicLibraryId}`);
      const ownerMapRef = firestore.doc(
          `public_library_owners/${publicLibraryId}`,
      );
      const reqRef = firestore.collection("library_join_requests").doc();

      if (!studentPhotoBase64 && !isTrustedPhotoUrl(rawStudentPhotoUrl)) {
        throw new HttpsError(
            "invalid-argument",
            "Student photo URL must be a trusted HTTPS Firebase/Google image URL.",
        );
      }

      // Pre-validate listing visibility before uploading any photo payload.
      const [prePubSnap, preOwnerMapSnap] = await Promise.all([
        publicRef.get(),
        ownerMapRef.get(),
      ]);
      if (!prePubSnap.exists || !preOwnerMapSnap.exists) {
        throw new HttpsError("not-found", "Library listing not found.");
      }
      const prePubData = prePubSnap.data() || {};
      if (prePubData.isPublished !== true) {
        throw new HttpsError(
            "failed-precondition",
            "This library is currently not visible in Student App.",
        );
      }
      if (prePubData.acceptingJoinRequests === false) {
        throw new HttpsError(
            "failed-precondition",
            "This library is not accepting online join requests right now.",
        );
      }

      const rawDeviceId = cleanText(data.deviceId);
      const requestDeviceIdHash = hashStudentDeviceId(rawDeviceId);
      const requestDeviceLabel = requestDeviceIdHash ?
        formatStudentDeviceLabel(data.deviceLabel, rawDeviceId) :
        "";

      let studentPhotoUrl = "";
      if (studentPhotoBase64) {
        studentPhotoUrl = await uploadPhoto({
          studentUid,
          requestId: reqRef.id,
          photoBase64: studentPhotoBase64,
        });
      } else if (rawStudentPhotoUrl) {
        studentPhotoUrl = rawStudentPhotoUrl.slice(0, 500);
      }

      return firestore.runTransaction(async (transaction) => {
        const [publicSnap, ownerMapSnap] = await Promise.all([
          transaction.get(publicRef),
          transaction.get(ownerMapRef),
        ]);

        if (!publicSnap.exists || !ownerMapSnap.exists) {
          throw new HttpsError("not-found", "Library listing not found.");
        }

        const pubData = publicSnap.data() || {};
        if (pubData.isPublished !== true) {
          throw new HttpsError(
              "failed-precondition",
              "This library is currently not visible in Student App.",
          );
        }
        if (pubData.acceptingJoinRequests === false) {
          throw new HttpsError(
              "failed-precondition",
              "This library is not accepting online join requests right now.",
          );
        }

        const ownerUid = cleanText((ownerMapSnap.data() || {}).ownerUid);
        const ownerLibPath = `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
        const ownerSubSnap = await transaction.get(
            firestore.doc(`users/${ownerUid}/subscription/current`),
        );
        const ownerSubData = ownerSubSnap.data() || {};
        const subPlanId = cleanText(ownerSubData.planId);
        const planSnap = subPlanId ?
          await transaction.get(firestore.doc(`plans/${subPlanId}`)) :
          null;
        const entitlement = resolveStudentAppEntitlement({
          subData: ownerSubData,
          planData: planSnap && planSnap.exists ? planSnap.data() : null,
          nowMs,
        });
        if (!entitlement.canAccessStudentApp) {
          throw new HttpsError(
              "failed-precondition",
              "This library is temporarily unavailable for online join requests.",
          );
        }

        const shareShifts = pubData.shareShifts !== false;
        const shareRooms = pubData.shareRooms !== false;
        const effectiveShiftId = shareShifts ? requestedShiftIdInput : "";
        const effectiveSeatDocId = shareRooms ? requestedSeatDocIdInput : "";

        const [shiftSnap, seatSnap, scheduleSnap] = await Promise.all([
          effectiveShiftId ?
            transaction.get(
                firestore.doc(`${ownerLibPath}/shifts/${effectiveShiftId}`),
            ) :
            Promise.resolve(null),
          effectiveSeatDocId ?
            transaction.get(
                firestore.doc(`${ownerLibPath}/seats/${effectiveSeatDocId}`),
            ) :
            Promise.resolve(null),
          effectiveSeatDocId ?
            transaction.get(
                firestore.doc(
                    `${ownerLibPath}/seat_schedules/${effectiveSeatDocId}`,
                ),
            ) :
            Promise.resolve(null),
        ]);

        let finalShiftId = "";
        let finalShiftLabel = requestedShiftInput;
        let finalFee = null;
        let finalBillingCycleDays = 30;
        let requestedShiftRange = null;

        if (effectiveShiftId) {
          if (!shiftSnap || !shiftSnap.exists) {
            throw new HttpsError(
                "failed-precondition",
                "Selected shift is no longer available. Please pick another shift.",
            );
          }
          const sData = shiftSnap.data() || {};
          if (sData.isActive === false) {
            throw new HttpsError(
                "failed-precondition",
                "Selected shift is no longer active. Please pick another shift.",
            );
          }
          const sName = sanitizeShortText(sData.shiftName, 60) || "Shift";
          const start = sanitizeShortText(sData.startTime, 20);
          const end = sanitizeShortText(sData.endTime, 20);
          const timings = start && end ? `${start} - ${end}` : "";
          const rawFee =
            sData.defaultMonthlyFee !== undefined &&
              sData.defaultMonthlyFee !== null ?
              sData.defaultMonthlyFee :
              sData.monthlyFee;
          const feeNum = normalizeFeeNumber(rawFee);
          finalShiftId = effectiveShiftId;
          finalShiftLabel = timings ? `${sName}: ${timings}` : sName;
          finalFee = feeNum > 0 ? Math.round(feeNum) : null;
          finalBillingCycleDays =
            readInt(
                sData.defaultBillingCycleDays !== undefined &&
                  sData.defaultBillingCycleDays !== null ?
                  sData.defaultBillingCycleDays :
                  sData.billingCycleDays,
                30,
            ) || 30;
          requestedShiftRange = computeShiftTimeRange(start, end);
        }

        let finalRoomId = shareRooms ? requestedRoomIdInput : "";
        let finalRoomName = shareRooms ? requestedRoomNameInput : "";
        let finalSeatDocId = "";
        let finalSeatNumber = shareRooms ? requestedSeatNumberInput : "";

        if (effectiveSeatDocId) {
          if (!seatSnap || !seatSnap.exists) {
            throw new HttpsError(
                "failed-precondition",
                "Selected seat is no longer available. Please pick another vacant seat.",
            );
          }
          const seatData = seatSnap.data() || {};
          if (seatData.isActive === false) {
            throw new HttpsError(
                "failed-precondition",
                "Selected seat is unavailable right now.",
            );
          }
          const schedData =
            scheduleSnap && scheduleSnap.exists ? scheduleSnap.data() || {} : {};
          const rawAssignments =
            schedData.activeAssignments &&
            typeof schedData.activeAssignments === "object" &&
            !Array.isArray(schedData.activeAssignments) ?
              schedData.activeAssignments :
              {};
          const assignmentEntries = Object.values(rawAssignments);
          if (
            assignmentEntries.length === 0 &&
            hasUnresolvedLegacyOccupancy(seatData)
          ) {
            throw new HttpsError(
                "failed-precondition",
                "Selected seat is currently occupied. Please pick another vacant seat.",
            );
          }
          if (finalShiftId) {
            const hasConflict = assignmentEntries.some((entry) => {
              if (!entry || typeof entry !== "object") return false;
              if (cleanText(entry.shiftId) === finalShiftId) return true;
              const sMin = readInt(entry.startMinutes, -1);
              const eMin = readInt(entry.endMinutes, -1);
              if (
                sMin >= 0 &&
                eMin >= 0 &&
                sMin !== eMin &&
                requestedShiftRange
              ) {
                return shiftRangesOverlap(
                    {
                      startMinutes: sMin,
                      endMinutes: eMin,
                      crossesMidnight: entry.crossesMidnight === true || eMin <= sMin,
                    },
                    requestedShiftRange,
                );
              }
              return false;
            });
            if (hasConflict) {
              throw new HttpsError(
                  "failed-precondition",
                  "Sorry, that seat was just booked for this shift. Please choose another vacant seat.",
              );
            }
          } else if (assignmentEntries.length > 0) {
            throw new HttpsError(
                "failed-precondition",
                "Select a shift first to check availability on this seat.",
            );
          }

          finalSeatDocId = effectiveSeatDocId;
          finalSeatNumber = seatDisplayNumber(effectiveSeatDocId, seatData);
          finalRoomId = cleanText(seatData.roomId) || finalRoomId;
          finalRoomName =
            sanitizeShortText(seatData.roomName, 80) || finalRoomName;
        }

        const libraryName = cleanText(pubData.name) || "Suneha Library";
        const libraryCode =
          cleanText(pubData.libraryCode) || DEFAULT_LIBRARY_ID;
        const requestedAtIso = new Date(nowMs).toISOString();

        transaction.set(reqRef, {
          id: reqRef.id,
          requestType: "new_admission",
          publicLibraryId,
          ownerUid,
          libraryId: DEFAULT_LIBRARY_ID,
          libraryCode,
          libraryName,
          studentUid,
          globalStudentCode: cleanText(profileData.globalStudentCode),
          studentEmail: cleanText(profileData.email),
          studentName,
          studentPhone: phoneDigits,
          fatherName,
          address,
          gender,
          studentPhotoUrl,
          ...(requestDeviceIdHash ?
            {requestDeviceIdHash, requestDeviceLabel} :
            {}),
          requestedShiftId: finalShiftId,
          requestedShift: finalShiftLabel,
          requestedFee: finalFee,
          requestedBillingCycleDays: finalBillingCycleDays,
          requestedRoomId: finalRoomId,
          requestedRoomName: finalRoomName,
          requestedSeatDocId: finalSeatDocId,
          requestedSeatNumber: finalSeatNumber,
          notes,
          status: "pending",
          requestedAt: Timestamp.fromMillis(nowMs),
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });

        return {
          request: {
            id: reqRef.id,
            libraryId: publicLibraryId,
            libraryName,
            requestType: "new_admission",
            studentName,
            studentPhone: phoneDigits,
            requestedShiftId: finalShiftId || null,
            requestedShift: finalShiftLabel,
            requestedFee: finalFee,
            requestedRoomName: finalRoomName || null,
            requestedSeatNumber: finalSeatNumber || null,
            studentPhotoUrl: studentPhotoUrl || null,
            requestedAt: requestedAtIso,
            status: "pending",
            notes: notes || null,
          },
        };
      });
    }

    if (action === "submitSeatClaimRequest") {
      if (cleanText(profileData.linkedLibraryOwnerUid)) {
        throw new HttpsError(
            "failed-precondition",
            "You are already linked to a library seat. Disconnect first before claiming another seat.",
        );
      }

      const publicLibraryId = cleanText(data.publicLibraryId);
      const studentName = sanitizeShortText(
          data.studentName || profileData.displayName,
          80,
      );
      const claimedSeatNumber = sanitizeShortText(data.claimedSeatNumber, 30);
      const claimedStudentCode = sanitizeShortText(
          data.claimedStudentCode,
          24,
      ).toUpperCase();
      const rawPhone = cleanText(data.studentPhone || profileData.phone);
      const phoneDigits = rawPhone.replace(/[^0-9+]/g, "");
      const notes = sanitizeShortText(data.notes, 200);
      const rawDeviceId = cleanText(data.deviceId);
      const requestDeviceIdHash = hashStudentDeviceId(rawDeviceId);
      const requestDeviceLabel = requestDeviceIdHash ?
        formatStudentDeviceLabel(data.deviceLabel, rawDeviceId) :
        "";

      if (!publicLibraryId) {
        throw new HttpsError("invalid-argument", "Select your library first.");
      }
      if (studentName.length < 2) {
        throw new HttpsError("invalid-argument", "Enter your full name.");
      }
      if (!claimedSeatNumber) {
        throw new HttpsError(
            "invalid-argument",
            "Enter your current Seat Number (e.g. A-04).",
        );
      }
      if (phoneDigits.length < 7 || phoneDigits.length > 16) {
        throw new HttpsError(
            "invalid-argument",
            "Enter the phone number registered with your library.",
        );
      }

      await consumeStudentRateLimit({
        firestore,
        collection: "student_claim_rate_limits",
        key: studentUid,
        nowMs,
        limitMessage: "Too many seat verification attempts. Please wait 15 minutes and try again.",
      });

      const existingSnap = await firestore
          .collection("library_join_requests")
          .where("studentUid", "==", studentUid)
          .get();

      let pendingCount = 0;
      for (const docSnap of existingSnap.docs || []) {
        const item = docSnap.data() || {};
        if (cleanText(item.status).toLowerCase() !== "pending") continue;
        pendingCount += 1;
        if (cleanText(item.publicLibraryId) === publicLibraryId) {
          throw new HttpsError(
              "already-exists",
              "Your verification request for this library is already pending owner approval.",
          );
        }
      }
      if (pendingCount >= 5) {
        throw new HttpsError(
            "resource-exhausted",
            "You can keep up to 5 pending requests at a time.",
        );
      }

      const publicRef = firestore.doc(`public_libraries/${publicLibraryId}`);
      const ownerMapRef = firestore.doc(
          `public_library_owners/${publicLibraryId}`,
      );
      const reqRef = firestore.collection("library_join_requests").doc();

      return firestore.runTransaction(async (transaction) => {
        const [publicSnap, ownerMapSnap] = await Promise.all([
          transaction.get(publicRef),
          transaction.get(ownerMapRef),
        ]);

        if (!publicSnap.exists || !ownerMapSnap.exists) {
          throw new HttpsError("not-found", "Library listing not found.");
        }
        const pubData = publicSnap.data() || {};
        if (pubData.isPublished !== true) {
          throw new HttpsError(
              "failed-precondition",
              "This library is currently not visible in Student App.",
          );
        }
        if (pubData.acceptingJoinRequests === false) {
          throw new HttpsError(
              "failed-precondition",
              "This library is not accepting online verification requests right now.",
          );
        }

        const ownerUid = cleanText((ownerMapSnap.data() || {}).ownerUid);
        const ownerSubSnap = await transaction.get(
            firestore.doc(`users/${ownerUid}/subscription/current`),
        );
        const ownerSubData = ownerSubSnap.data() || {};
        const subPlanId = cleanText(ownerSubData.planId);
        const planSnap = subPlanId ?
          await transaction.get(firestore.doc(`plans/${subPlanId}`)) :
          null;
        const entitlement = resolveStudentAppEntitlement({
          subData: ownerSubData,
          planData: planSnap && planSnap.exists ? planSnap.data() : null,
          nowMs,
        });
        if (!entitlement.canAccessStudentApp) {
          throw new HttpsError(
              "failed-precondition",
              "This library is temporarily unavailable for online requests.",
          );
        }

        const libraryName = cleanText(pubData.name) || "Suneha Library";
        const libraryCode =
          cleanText(pubData.libraryCode) || DEFAULT_LIBRARY_ID;
        const requestedAtIso = new Date(nowMs).toISOString();

        // Store ONLY student-submitted fields (zero server match leaks on student-readable doc).
        transaction.set(reqRef, {
          id: reqRef.id,
          requestType: "seat_claim",
          publicLibraryId,
          ownerUid,
          libraryId: DEFAULT_LIBRARY_ID,
          libraryCode,
          libraryName,
          studentUid,
          globalStudentCode: cleanText(profileData.globalStudentCode),
          studentEmail: cleanText(profileData.email),
          studentName,
          studentPhone: phoneDigits,
          claimedStudentCode,
          claimedSeatNumber,
          ...(requestDeviceIdHash ?
            {requestDeviceIdHash, requestDeviceLabel} :
            {}),
          requestedShift: "Existing Seat",
          requestedSeatNumber: claimedSeatNumber,
          notes,
          status: "pending",
          requestedAt: Timestamp.fromMillis(nowMs),
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });

        return {
          request: {
            id: reqRef.id,
            libraryId: publicLibraryId,
            libraryName,
            requestType: "seat_claim",
            studentName,
            studentPhone: phoneDigits,
            claimedStudentCode: claimedStudentCode || null,
            claimedSeatNumber,
            requestedShift: "Existing Seat",
            requestedSeatNumber: claimedSeatNumber,
            requestedAt: requestedAtIso,
            status: "pending",
            notes: notes || null,
          },
        };
      });
    }

    if (action === "cancelJoinRequest") {
      const requestId = cleanText(data.requestId);
      if (!requestId) {
        throw new HttpsError("invalid-argument", "Request ID is required.");
      }

      const reqRef = firestore.doc(`library_join_requests/${requestId}`);
      return firestore.runTransaction(async (transaction) => {
        const reqSnap = await transaction.get(reqRef);
        if (!reqSnap.exists) {
          throw new HttpsError("not-found", "Join request not found.");
        }
        const reqData = reqSnap.data() || {};
        if (cleanText(reqData.studentUid) !== studentUid) {
          throw new HttpsError(
              "permission-denied",
              "You can only cancel your own join requests.",
          );
        }
        if (cleanText(reqData.status).toLowerCase() !== "pending") {
          throw new HttpsError(
              "failed-precondition",
              "Only pending requests can be cancelled.",
          );
        }

        transaction.set(
            reqRef,
            {
              status: "cancelled",
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
        return {cancelled: true, requestId};
      });
    }

    if (action === "listMyJoinRequests") {
      const snap = await firestore
          .collection("library_join_requests")
          .where("studentUid", "==", studentUid)
          .get();
      const rows = (snap.docs || [])
          .map((docSnap) => {
            const d = docSnap.data() || {};
            const reqMs = toUtcMillis(d.requestedAt) || toUtcMillis(d.createdAt) || nowMs;
            const requestedFee =
              d.requestedFee !== undefined && d.requestedFee !== null ?
                readInt(d.requestedFee, 0) || null :
                null;
            return {
              id: docSnap.id,
              libraryId: cleanText(d.publicLibraryId),
              libraryName: cleanText(d.libraryName),
              requestType: cleanText(d.requestType) || "new_admission",
              claimedStudentCode: cleanText(d.claimedStudentCode) || null,
              claimedSeatNumber: cleanText(d.claimedSeatNumber) || null,
              studentName: cleanText(d.studentName),
              studentPhone: cleanText(d.studentPhone),
              requestedShiftId: cleanText(d.requestedShiftId) || null,
              requestedShift: cleanText(d.requestedShift),
              requestedFee,
              requestedRoomName: cleanText(d.requestedRoomName) || null,
              requestedSeatNumber: cleanText(d.requestedSeatNumber) || null,
              studentPhotoUrl: cleanText(d.studentPhotoUrl) || null,
              requestedAt: new Date(reqMs).toISOString(),
              status: cleanText(d.status) || "pending",
              notes: cleanText(d.notes) || null,
              ownerNote: cleanText(d.ownerNote) || null,
              assignedSeatNumber: cleanText(d.assignedSeatNumber) || null,
              assignedStudentCode: cleanText(d.assignedStudentCode) || null,
              _sortMs: reqMs,
            };
          })
          .sort((a, b) => b._sortMs - a._sortMs)
          .map(({_sortMs, ...rest}) => rest);
      return {requests: rows};
    }

    throw new HttpsError("invalid-argument", "Unsupported student directory action.");
  };
}

function createUpdateOwnerLibraryProfileHandler({
  firestore,
  firebaseAuth,
}) {
  return async (request) => {
    const ownerUid = await assertVerifiedOwner({
      firestore,
      firebaseAuth,
      request,
    });

    const data = (request && request.data) || {};
    const ownerName = sanitizeShortText(data.ownerName, 100);
    const libraryName = sanitizeShortText(data.libraryName, 120);
    const country = sanitizeShortText(data.country, 80);
    const state = sanitizeShortText(data.state, 80);
    const district = sanitizeShortText(data.district, 80);
    const town = sanitizeShortText(data.town, 80);
    const requestedCode = normalizeAndValidateLibraryCode(data.libraryCode);

    if (ownerName.length < 2) {
      throw new HttpsError("invalid-argument", "Enter owner full name.");
    }
    if (libraryName.length < 2) {
      throw new HttpsError("invalid-argument", "Enter library name.");
    }

    const libPath = `users/${ownerUid}/libraries/${DEFAULT_LIBRARY_ID}`;
    const publicId = derivePublicLibraryId(ownerUid);
    const userRef = firestore.doc(`users/${ownerUid}`);
    const profileRef = firestore.doc(`users/${ownerUid}/profile/main`);
    const libRef = firestore.doc(libPath);
    const statsRef = firestore.doc(`${libPath}/dashboard_stats/current`);
    const configRef = firestore.doc(`${libPath}/student_app_config/listing`);
    const publicRef = firestore.doc(`public_libraries/${publicId}`);
    const ownerMapRef = firestore.doc(`public_library_owners/${publicId}`);

    const saved = await firestore.runTransaction(async (transaction) => {
      const [
        userSnap,
        profileSnap,
        libSnap,
        statsSnap,
        configSnap,
        publicSnap,
        ownerMapSnap,
      ] = await Promise.all([
        transaction.get(userRef),
        transaction.get(profileRef),
        transaction.get(libRef),
        transaction.get(statsRef),
        transaction.get(configRef),
        transaction.get(publicRef),
        transaction.get(ownerMapRef),
      ]);

      const userData = userSnap.exists ? (userSnap.data() || {}) : {};
      const profData = profileSnap.exists ? (profileSnap.data() || {}) : {};
      const libData = libSnap.exists ? (libSnap.data() || {}) : {};
      const cfgData = configSnap.exists ? (configSnap.data() || {}) : {};

      const previousCode = resolveEffectiveLibraryCode({
        cfgData,
        libData,
        profData,
        userData,
      });
      const resolvedLibraryCode = requestedCode ?
        requestedCode.libraryCode :
        previousCode;
      const resolvedCodeLower = resolvedLibraryCode.toLowerCase();

      const applyCodeIndexWrites = await prepareLibraryCodeReservation({
        transaction,
        firestore,
        ownerUid,
        previousCode,
        nextCode: resolvedLibraryCode,
        ownedCodes: [
          previousCode,
          userData.username,
          userData.userId,
          profData.username,
          profData.userId,
          libData.username,
          libData.userId,
          cfgData.libraryCode,
        ],
      });

      const resolvedPhone = firstCleanText(
          profData.phone,
          userData.phone,
          libData.phone,
      );
      const cityValue = town || district;
      const addressMap = {
        country,
        state,
        district,
        town,
        village: town,
      };
      const commonPatch = {
        ownerName,
        libraryOwnerName: ownerName,
        libraryName,
        libraryCode: resolvedLibraryCode,
        libraryCodeLower: resolvedCodeLower,
        country,
        state,
        district,
        town,
        village: town,
        address: addressMap,
        updatedAt: FieldValue.serverTimestamp(),
      };

      applyCodeIndexWrites();
      transaction.set(userRef, commonPatch, {merge: true});
      transaction.set(profileRef, commonPatch, {merge: true});
      transaction.set(libRef, commonPatch, {merge: true});
      if (statsSnap.exists) {
        transaction.set(
            statsRef,
            {
              libraryName,
              ownerName,
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
      }

      const directoryPatch = {
        libraryCode: resolvedLibraryCode,
        libraryCodeLower: resolvedCodeLower,
        name: libraryName,
        ...(cityValue ? {city: cityValue} : {}),
        ...(state ? {state} : {}),
        ...(resolvedPhone ? {contactPhone: resolvedPhone} : {}),
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (configSnap.exists) {
        transaction.set(configRef, directoryPatch, {merge: true});
      }
      if (publicSnap.exists) {
        transaction.set(publicRef, directoryPatch, {merge: true});
      }
      if (ownerMapSnap.exists) {
        transaction.set(
            ownerMapRef,
            {
              libraryCode: resolvedLibraryCode,
              updatedAt: FieldValue.serverTimestamp(),
            },
            {merge: true},
        );
      }

      return {
        saved: true,
        libraryCode: resolvedLibraryCode,
        libraryName,
        ownerName,
        changedIdentity:
          resolvedLibraryCode !== previousCode ||
          libraryName !== cleanText(libData.libraryName),
      };
    });

    if (saved.changedIdentity) {
      await syncLinkedStudentsLibraryIdentity({
        firestore,
        ownerUid,
        libraryCode: saved.libraryCode,
        libraryName: saved.libraryName,
      });
    }

    return {
      saved: true,
      libraryCode: saved.libraryCode,
      libraryName: saved.libraryName,
      ownerName: saved.ownerName,
    };
  };
}

exports.manageStudentAppDirectory = onCall(
    createManageStudentAppDirectoryHandler({
      firestore: getFirestore(),
      firebaseAuth: require("firebase-admin/auth").getAuth(),
    }),
);

exports.updateOwnerLibraryProfile = onCall(
    createUpdateOwnerLibraryProfileHandler({
      firestore: getFirestore(),
      firebaseAuth: require("firebase-admin/auth").getAuth(),
    }),
);

exports.studentLibraryDirectory = onCall(
    createStudentLibraryDirectoryHandler({
      firestore: getFirestore(),
    }),
);

exports._test = {
  derivePublicLibraryId,
  sanitizeFacilities,
  sanitizeCoordinates,
  sanitizeLibraryPhotoUrls,
  normalizeAndValidateLibraryCode,
  resolveEffectiveLibraryCode,
  buildShiftSummaries,
  buildRoomAndSeatInventory,
  createManageStudentAppDirectoryHandler,
  createUpdateOwnerLibraryProfileHandler,
  createStudentLibraryDirectoryHandler,
};
