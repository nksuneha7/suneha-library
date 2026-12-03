/* eslint-disable require-jsdoc, max-len */

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const {
  onDocumentWritten,
} = require("firebase-functions/v2/firestore");

const {
  getFirestore,
  FieldValue,
} = require("firebase-admin/firestore");

const db = getFirestore();
const {assertOwnerNotBlocked} = require("./owner_account_guard");

const SEARCH_SCHEMA_VERSION = 2;
const SEARCH_SHARD_COUNT = 8;
const DEFAULT_LIBRARY_ID = "default_library";

function cleanText(value) {
  return value == null ? "" : String(value).trim();
}

function safeMap(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return {};
  }

  return value;
}

function positiveInt(value) {
  const number = Number(value);

  if (!Number.isFinite(number) || number < 0) {
    return 0;
  }

  return Math.floor(number);
}

function normalizePhone(value) {
  return cleanText(value).replace(/[^0-9]/g, "");
}

function shardForStudentId(studentId) {
  let hash = 2166136261;

  for (let index = 0; index < studentId.length; index += 1) {
    hash ^= studentId.charCodeAt(index);

    hash +=
      (hash << 1) +
      (hash << 4) +
      (hash << 7) +
      (hash << 8) +
      (hash << 24);
  }

  return (hash >>> 0) % SEARCH_SHARD_COUNT;
}

function compactStudent(studentId, data) {
  const value = safeMap(data);

  const studentName = cleanText(
      value.studentName || value.name,
  );

  const fatherName = cleanText(
      value.fatherName || value.father,
  );

  const phoneNumber = cleanText(
      value.phoneNumber || value.mobile || value.phone,
  );

  const homePhone = cleanText(
      value.homePhone || value.altPhone,
  );

  const studentCode = cleanText(value.studentCode);
  const photoUrl = cleanText(value.photoUrl);
  const seatId = cleanText(value.seatId);
  const roomId = cleanText(value.roomId);
  const roomName = cleanText(value.roomName);
  const studentType = cleanText(
      value.studentType || value.type || value.status,
  );

  return {
    id: studentId,

    studentName,
    studentNameLower: studentName.toLowerCase(),

    fatherName,
    fatherNameLower: fatherName.toLowerCase(),

    phoneNumber,
    phoneSearch: normalizePhone(phoneNumber),
    photoUrl: photoUrl,

    homePhone,
    homePhoneSearch: normalizePhone(homePhone),

    studentCode,
    studentCodeLower: studentCode.toLowerCase(),

    studentCodeNumber: positiveInt(value.studentCodeNumber),

    seatId,
    seatIdLower: seatId.toLowerCase(),

    roomId,
    roomName,
    roomNameLower: roomName.toLowerCase(),

    studentType,
    studentTypeLower: studentType.toLowerCase(),
  };
}

function visibleStudent(snapshot) {
  if (!snapshot || !snapshot.exists) {
    return false;
  }

  const data = snapshot.data() || {};

  return data.isDeleted !== true;
}

function searchCollectionRef(uid, libraryId) {
  return db
      .collection("users")
      .doc(uid)
      .collection("libraries")
      .doc(libraryId)
      .collection("student_search_index");
}

async function updateStudentSearchShard(event) {
  const uid = cleanText(event.params.uid);
  const libraryId = cleanText(event.params.libraryId);
  const studentId = cleanText(event.params.studentId);

  if (!uid || !libraryId || !studentId) {
    return;
  }

  const before = event.data && event.data.before;
  const after = event.data && event.data.after;

  const existedBefore = visibleStudent(before);
  const existsAfter = visibleStudent(after);

  const shardNumber = shardForStudentId(studentId);
  const shardId = `shard_${shardNumber}`;

  const indexRef = searchCollectionRef(uid, libraryId);
  const metaRef = indexRef.doc("meta");
  const shardRef = indexRef.doc(shardId);

  await db.runTransaction(async (transaction) => {
    const metaSnapshot = await transaction.get(metaRef);
    const shardSnapshot = await transaction.get(shardRef);

    const metaData = metaSnapshot.data() || {};
    const shardData = shardSnapshot.data() || {};

    const entries = Object.assign(
        {},
        safeMap(shardData.entries),
    );

    if (existsAfter) {
      entries[studentId] = compactStudent(
          studentId,
          after.data() || {},
      );
    } else {
      delete entries[studentId];
    }

    const previousShardVersion =
      positiveInt(shardData.version);

    const nextShardVersion =
      previousShardVersion + 1;

    const shardVersions = Object.assign(
        {},
        safeMap(metaData.shardVersions),
    );

    shardVersions[shardId] = nextShardVersion;

    let countDelta = 0;

    if (!existedBefore && existsAfter) {
      countDelta = 1;
    } else if (existedBefore && !existsAfter) {
      countDelta = -1;
    }

    const previousStudentCount =
      positiveInt(metaData.studentCount);

    const nextStudentCount = Math.max(
        0,
        previousStudentCount + countDelta,
    );

    transaction.set(
        shardRef,
        {
          schemaVersion: SEARCH_SCHEMA_VERSION,
          shardId,
          shardNumber,
          version: nextShardVersion,
          entries,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {
          merge: false,
        },
    );

    transaction.set(
        metaRef,
        {
          schemaVersion: SEARCH_SCHEMA_VERSION,
          shardCount: SEARCH_SHARD_COUNT,
          buildComplete: metaData.buildComplete === true,
          version: positiveInt(metaData.version) + 1,
          studentCount: nextStudentCount,
          shardVersions,
          updatedAt: FieldValue.serverTimestamp(),
        },
        {
          merge: true,
        },
    );
  });
}

const syncStudentSearchIndex = onDocumentWritten(
    {
      document:
        "users/{uid}/libraries/{libraryId}/students/{studentId}",
      region: "us-central1",
    },
    updateStudentSearchShard,
);

const ensureStudentSearchIndex = onCall(
    {
      region: "us-central1",
    },
    async (request) => {
      const uid =
        request &&
        request.auth &&
        cleanText(request.auth.uid);

      if (!uid) {
        throw new HttpsError(
            "unauthenticated",
            "Please log in to continue.",
        );
      }

      await assertOwnerNotBlocked(db, uid);

      const requestedLibraryId = cleanText(
          request.data && request.data.libraryId,
      );

      const libraryId =
        requestedLibraryId || DEFAULT_LIBRARY_ID;

      const indexRef =
        searchCollectionRef(uid, libraryId);

      const metaRef =
        indexRef.doc("meta");

      const metaSnapshot =
        await metaRef.get();

      const existingMeta =
        metaSnapshot.data() || {};

      if (
        metaSnapshot.exists &&
       positiveInt(existingMeta.schemaVersion) ===
         SEARCH_SCHEMA_VERSION &&
       positiveInt(existingMeta.shardCount) ===
         SEARCH_SHARD_COUNT &&
       existingMeta.buildComplete === true
      ) {
        return {
          ok: true,
          created: false,
          schemaVersion: SEARCH_SCHEMA_VERSION,
          shardCount: SEARCH_SHARD_COUNT,
          studentCount:
            positiveInt(existingMeta.studentCount),
        };
      }

      const studentsSnapshot = await db
          .collection("users")
          .doc(uid)
          .collection("libraries")
          .doc(libraryId)
          .collection("students")
          .get();

      const shards = [];

      for (
        let index = 0;
        index < SEARCH_SHARD_COUNT;
        index += 1
      ) {
        shards.push({});
      }

      let studentCount = 0;

      for (const studentDoc of studentsSnapshot.docs) {
        const data = studentDoc.data() || {};

        if (data.isDeleted === true) {
          continue;
        }

        const shardNumber =
          shardForStudentId(studentDoc.id);

        shards[shardNumber][studentDoc.id] =
          compactStudent(
              studentDoc.id,
              data,
          );

        studentCount += 1;
      }

      const batch = db.batch();
      const shardVersions = {};

      for (
        let shardNumber = 0;
        shardNumber < SEARCH_SHARD_COUNT;
        shardNumber += 1
      ) {
        const shardId =
               `shard_${shardNumber}`;

        shardVersions[shardId] = 1;

        batch.set(
            indexRef.doc(shardId),
            {
              schemaVersion:
                     SEARCH_SCHEMA_VERSION,

              shardCount:
                     SEARCH_SHARD_COUNT,

              version: 1,

              entries:
                     shards[shardNumber],

              updatedAt:
                     FieldValue.serverTimestamp(),
            },
            {
              merge: false,
            },
        );
      }

      batch.set(
          metaRef,
          {
            schemaVersion:
                   SEARCH_SCHEMA_VERSION,

            shardCount:
                   SEARCH_SHARD_COUNT,

            buildComplete: true,

            version: 1,

            studentCount,

            shardVersions,

            updatedAt:
                   FieldValue.serverTimestamp(),
          },
          {
            merge: false,
          },
      );

      await batch.commit();

      return {
        ok: true,
        created: true,
        schemaVersion: SEARCH_SCHEMA_VERSION,
        shardCount: SEARCH_SHARD_COUNT,
        studentCount,
      };
    },
);

module.exports = {
  syncStudentSearchIndex,
  ensureStudentSearchIndex,
};
