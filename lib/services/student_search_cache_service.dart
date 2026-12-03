import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';

class StudentSearchEntry {
  final String id;
  final String studentName;
  final String fatherName;
  final String phoneNumber;
  final String homePhone;
  final String studentCode;
  final int studentCodeNumber;
  final String seatId;
  final String roomId;
  final String roomName;
  final String studentType;
  final String photoUrl;

  const StudentSearchEntry({
    required this.id,
    required this.studentName,
    required this.fatherName,
    required this.phoneNumber,
    required this.homePhone,
    required this.studentCode,
    required this.studentCodeNumber,
    required this.seatId,
    required this.roomId,
    required this.roomName,
    required this.studentType,
    required this.photoUrl,
  });

  factory StudentSearchEntry.fromMap(
    String fallbackId,
    Map<String, dynamic> map,
  ) {
    return StudentSearchEntry(
      id: _text(map['id']).isNotEmpty ? _text(map['id']) : fallbackId,
      studentName: _text(map['studentName']),
      fatherName: _text(map['fatherName']),
      phoneNumber: _text(map['phoneNumber']),
      homePhone: _text(map['homePhone']),
      studentCode: _text(map['studentCode']),
      studentCodeNumber: _intValue(map['studentCodeNumber']),
      seatId: _text(map['seatId']),
      roomId: _text(map['roomId']),
      roomName: _text(map['roomName']),
      studentType: _text(map['studentType']),
      photoUrl: _text(map['photoUrl']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'studentName': studentName,
      'fatherName': fatherName,
      'phoneNumber': phoneNumber,
      'homePhone': homePhone,
      'studentCode': studentCode,
      'studentCodeNumber': studentCodeNumber,
      'seatId': seatId,
      'roomId': roomId,
      'roomName': roomName,
      'studentType': studentType,
      'photoUrl': photoUrl,
    };
  }

  String get _nameLower => studentName.trim().toLowerCase();
  String get _fatherLower => fatherName.trim().toLowerCase();
  String get _codeLower => studentCode.trim().toLowerCase();
  String get _seatLower => seatId.trim().toLowerCase();
  String get _roomLower => roomName.trim().toLowerCase();

  String get _phoneSearch => _digits(phoneNumber);
  String get _homePhoneSearch => _digits(homePhone);

  bool matches(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();

    if (query.isEmpty) {
      return true;
    }

    final queryDigits = _digits(query);

    return _nameLower.contains(query) ||
        _fatherLower.contains(query) ||
        _codeLower.contains(query) ||
        _seatLower.contains(query) ||
        _roomLower.contains(query) ||
        (queryDigits.isNotEmpty &&
            (_phoneSearch.contains(queryDigits) ||
                _homePhoneSearch.contains(queryDigits)));
  }

  int searchScore(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    final queryDigits = _digits(query);

    if (query.isEmpty) return 100;

    if (_codeLower == query) return 0;

    if (queryDigits.isNotEmpty &&
        (_phoneSearch == queryDigits || _homePhoneSearch == queryDigits)) {
      return 1;
    }

    if (_nameLower == query) return 2;
    if (_nameLower.startsWith(query)) return 3;
    if (_codeLower.startsWith(query)) return 4;

    if (queryDigits.isNotEmpty &&
        (_phoneSearch.startsWith(queryDigits) ||
            _homePhoneSearch.startsWith(queryDigits))) {
      return 5;
    }

    if (_seatLower == query) return 6;
    if (_roomLower == query) return 7;

    if (_nameLower.contains(query)) return 8;
    if (_fatherLower.contains(query)) return 9;
    if (_codeLower.contains(query)) return 10;
    if (_seatLower.contains(query)) return 11;
    if (_roomLower.contains(query)) return 12;

    return 50;
  }

  static String _text(dynamic value) {
    return value == null ? '' : value.toString().trim();
  }

  static int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static String _digits(String value) {
    return value.replaceAll(RegExp(r'[^0-9]'), '');
  }
}

class StudentSearchLoadResult {
  final List<StudentSearchEntry> entries;
  final bool serverChecked;
  final int downloadedShardCount;
  final bool usedPersistentCache;

  const StudentSearchLoadResult({
    required this.entries,
    required this.serverChecked,
    required this.downloadedShardCount,
    required this.usedPersistentCache,
  });
}

class _StudentSearchDiskCache {
  final int schemaVersion;
  final String ownerUid;
  final String libraryId;
  final int metaVersion;
  final int shardCount;
  final Map<String, int> shardVersions;
  final Map<String, Map<String, StudentSearchEntry>> shards;
  final DateTime? lastServerCheckAt;

  const _StudentSearchDiskCache({
    required this.schemaVersion,
    required this.ownerUid,
    required this.libraryId,
    required this.metaVersion,
    required this.shardCount,
    required this.shardVersions,
    required this.shards,
    required this.lastServerCheckAt,
  });

  factory _StudentSearchDiskCache.fromMap(
    Map<String, dynamic> map,
  ) {
    final rawShardVersions = map['shardVersions'] is Map
        ? Map<String, dynamic>.from(
            map['shardVersions'] as Map,
          )
        : <String, dynamic>{};

    final shardVersions = <String, int>{};

    for (final entry in rawShardVersions.entries) {
      shardVersions[entry.key] = _intValue(entry.value);
    }

    final rawShards = map['shards'] is Map
        ? Map<String, dynamic>.from(
            map['shards'] as Map,
          )
        : <String, dynamic>{};

    final shards = <String, Map<String, StudentSearchEntry>>{};

    for (final shardEntry in rawShards.entries) {
      final rawEntries = shardEntry.value is Map
          ? Map<String, dynamic>.from(
              shardEntry.value as Map,
            )
          : <String, dynamic>{};

      final entries = <String, StudentSearchEntry>{};

      for (final studentEntry in rawEntries.entries) {
        if (studentEntry.value is! Map) {
          continue;
        }

        entries[studentEntry.key] = StudentSearchEntry.fromMap(
          studentEntry.key,
          Map<String, dynamic>.from(
            studentEntry.value as Map,
          ),
        );
      }

      shards[shardEntry.key] = entries;
    }

    return _StudentSearchDiskCache(
      schemaVersion: _intValue(map['schemaVersion']),
      ownerUid: _text(map['ownerUid']),
      libraryId: _text(map['libraryId']),
      metaVersion: _intValue(map['metaVersion']),
      shardCount: _intValue(map['shardCount']),
      shardVersions: shardVersions,
      shards: shards,
      lastServerCheckAt: DateTime.tryParse(
        _text(map['lastServerCheckAt']),
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'schemaVersion': schemaVersion,
      'ownerUid': ownerUid,
      'libraryId': libraryId,
      'metaVersion': metaVersion,
      'shardCount': shardCount,
      'shardVersions': shardVersions,
      'shards': {
        for (final shard in shards.entries)
          shard.key: {
            for (final student in shard.value.entries)
              student.key: student.value.toMap(),
          },
      },
      'lastServerCheckAt': lastServerCheckAt?.toIso8601String(),
    };
  }

  List<StudentSearchEntry> get allEntries {
    final byId = <String, StudentSearchEntry>{};

    for (final shard in shards.values) {
      byId.addAll(shard);
    }

    return byId.values.toList(growable: false);
  }

  static String _text(dynamic value) {
    return value == null ? '' : value.toString().trim();
  }

  static int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class StudentSearchCacheService {
  StudentSearchCacheService._();

  static final StudentSearchCacheService instance =
      StudentSearchCacheService._();

  static const String defaultLibraryId = 'default_library';
  static const int currentSchemaVersion = 2;

  /// Same cached search data is reused for this duration.
  /// During this period typing/search does not call Firestore.
  static const Duration serverCheckInterval = Duration(minutes: 10);

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  final Map<String, _StudentSearchDiskCache> _memory =
      <String, _StudentSearchDiskCache>{};

  Future<StudentSearchLoadResult>? _refreshInFlight;
  String? _refreshInFlightKey;

  Future<StudentSearchLoadResult> load({
    String libraryId = defaultLibraryId,
    bool forceServerCheck = false,
  }) async {
    final uid = _auth.currentUser?.uid.trim() ?? '';

    if (uid.isEmpty) {
      throw StateError(
        'Authenticated owner is required for student search.',
      );
    }

    final key = _cacheKey(uid, libraryId);

    var cache = _memory[key];

    if (cache == null) {
      cache = await _readDiskCache(
        ownerUid: uid,
        libraryId: libraryId,
      );

      if (cache != null) {
        _memory[key] = cache;
      }
    }

    final now = DateTime.now();

    final cacheFresh = cache != null &&
        cache.lastServerCheckAt != null &&
        now.difference(cache.lastServerCheckAt!).abs() < serverCheckInterval;

    if (!forceServerCheck && cacheFresh) {
      return StudentSearchLoadResult(
        entries: cache.allEntries,
        serverChecked: false,
        downloadedShardCount: 0,
        usedPersistentCache: true,
      );
    }

    if (_refreshInFlight != null && _refreshInFlightKey == key) {
      return _refreshInFlight!;
    }

    final future = _refreshFromServer(
      ownerUid: uid,
      libraryId: libraryId,
      existingCache: cache,
    );

    _refreshInFlight = future;
    _refreshInFlightKey = key;

    try {
      return await future;
    } finally {
      if (_refreshInFlightKey == key) {
        _refreshInFlight = null;
        _refreshInFlightKey = null;
      }
    }
  }

  Future<List<StudentSearchEntry>> cachedOnly({
    String libraryId = defaultLibraryId,
  }) async {
    final uid = _auth.currentUser?.uid.trim() ?? '';

    if (uid.isEmpty) {
      return const <StudentSearchEntry>[];
    }

    final key = _cacheKey(uid, libraryId);

    var cache = _memory[key];

    cache ??= await _readDiskCache(
      ownerUid: uid,
      libraryId: libraryId,
    );

    if (cache == null) {
      return const <StudentSearchEntry>[];
    }

    _memory[key] = cache;

    return cache.allEntries;
  }

  List<StudentSearchEntry> search(
    Iterable<StudentSearchEntry> entries,
    String query, {
    int limit = 50,
  }) {
    final trimmed = query.trim();

    if (trimmed.isEmpty) {
      return const <StudentSearchEntry>[];
    }

    final matches = entries.where((entry) => entry.matches(trimmed)).toList();

    matches.sort((a, b) {
      final scoreCompare = a.searchScore(trimmed).compareTo(
            b.searchScore(trimmed),
          );

      if (scoreCompare != 0) {
        return scoreCompare;
      }

      return a.studentName.toLowerCase().compareTo(
            b.studentName.toLowerCase(),
          );
    });

    if (matches.length <= limit) {
      return matches;
    }

    return matches.take(limit).toList(growable: false);
  }

  Future<void> markStale({
    String libraryId = defaultLibraryId,
  }) async {
    final uid = _auth.currentUser?.uid.trim() ?? '';

    if (uid.isEmpty) return;

    final key = _cacheKey(uid, libraryId);

    var cache = _memory[key];

    cache ??= await _readDiskCache(
      ownerUid: uid,
      libraryId: libraryId,
    );

    if (cache == null) return;

    final stale = _StudentSearchDiskCache(
      schemaVersion: cache.schemaVersion,
      ownerUid: cache.ownerUid,
      libraryId: cache.libraryId,
      metaVersion: cache.metaVersion,
      shardCount: cache.shardCount,
      shardVersions: cache.shardVersions,
      shards: cache.shards,
      lastServerCheckAt: null,
    );

    _memory[key] = stale;
    await _writeDiskCache(stale);
  }

  Future<void> clearCurrentOwnerCache({
    String libraryId = defaultLibraryId,
  }) async {
    final uid = _auth.currentUser?.uid.trim() ?? '';

    if (uid.isEmpty) return;

    final key = _cacheKey(uid, libraryId);

    _memory.remove(key);

    final file = await _cacheFile(
      ownerUid: uid,
      libraryId: libraryId,
    );

    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<StudentSearchLoadResult> _refreshFromServer({
    required String ownerUid,
    required String libraryId,
    required _StudentSearchDiskCache? existingCache,
  }) async {
    var metaSnapshot = await _metaRef(
      ownerUid,
      libraryId,
    ).get(
      const GetOptions(source: Source.server),
    );

    var meta = metaSnapshot.data() ?? {};

    final needsInitialBuild =
        !metaSnapshot.exists || meta['buildComplete'] != true;

    if (needsInitialBuild) {
      await _ensureIndex(libraryId);

      metaSnapshot = await _metaRef(
        ownerUid,
        libraryId,
      ).get(
        const GetOptions(source: Source.server),
      );

      meta = metaSnapshot.data() ?? {};
    }

    if (!metaSnapshot.exists || meta['buildComplete'] != true) {
      throw StateError(
        'Student search index initialization is incomplete.',
      );
    }

    var serverSchemaVersion = _intValue(meta['schemaVersion']);

    if (serverSchemaVersion != currentSchemaVersion) {
      await _ensureIndex(libraryId);

      metaSnapshot = await _metaRef(
        ownerUid,
        libraryId,
      ).get(
        const GetOptions(source: Source.server),
      );

      meta = metaSnapshot.data() ?? {};

      if (!metaSnapshot.exists || meta['buildComplete'] != true) {
        throw StateError(
          'Student search index migration is incomplete.',
        );
      }

      serverSchemaVersion = _intValue(meta['schemaVersion']);
    }

    if (serverSchemaVersion != currentSchemaVersion) {
      throw StateError(
        'Unsupported student search index schema: '
        '$serverSchemaVersion',
      );
    }

    final serverMetaVersion = _intValue(meta['version']);

    final serverShardCount = _intValue(meta['shardCount']);

    final serverShardVersions = _readShardVersions(
      meta['shardVersions'],
    );

    if (serverShardCount <= 0) {
      throw StateError(
        'Student search index shard count is invalid.',
      );
    }

    final existingValid = existingCache != null &&
        existingCache.schemaVersion == currentSchemaVersion &&
        existingCache.ownerUid == ownerUid &&
        existingCache.libraryId == libraryId &&
        existingCache.shardCount == serverShardCount;

    if (existingValid && existingCache.metaVersion == serverMetaVersion) {
      final unchanged = _StudentSearchDiskCache(
        schemaVersion: currentSchemaVersion,
        ownerUid: ownerUid,
        libraryId: libraryId,
        metaVersion: serverMetaVersion,
        shardCount: serverShardCount,
        shardVersions: serverShardVersions,
        shards: existingCache.shards,
        lastServerCheckAt: DateTime.now(),
      );

      final key = _cacheKey(ownerUid, libraryId);
      _memory[key] = unchanged;

      await _writeDiskCache(unchanged);

      return StudentSearchLoadResult(
        entries: unchanged.allEntries,
        serverChecked: true,
        downloadedShardCount: 0,
        usedPersistentCache: true,
      );
    }

    final nextShards = <String, Map<String, StudentSearchEntry>>{};

    if (existingValid) {
      for (final shard in existingCache.shards.entries) {
        nextShards[shard.key] = Map<String, StudentSearchEntry>.from(
          shard.value,
        );
      }
    }

    final changedShardIds = <String>[];

    for (var shardNumber = 0;
        shardNumber < serverShardCount;
        shardNumber += 1) {
      final shardId = 'shard_$shardNumber';

      final serverVersion = serverShardVersions[shardId] ?? 0;

      final localVersion =
          existingValid ? existingCache.shardVersions[shardId] ?? 0 : -1;

      if (!existingValid ||
          serverVersion != localVersion ||
          !nextShards.containsKey(shardId)) {
        changedShardIds.add(shardId);
      }
    }

    final snapshots = await Future.wait(
      changedShardIds.map(
        (shardId) => _shardRef(
          ownerUid,
          libraryId,
          shardId,
        ).get(
          const GetOptions(source: Source.server),
        ),
      ),
    );

    for (var index = 0; index < changedShardIds.length; index += 1) {
      final shardId = changedShardIds[index];
      final snapshot = snapshots[index];

      final data = snapshot.data() ?? {};

      final rawEntries = data['entries'] is Map
          ? Map<String, dynamic>.from(
              data['entries'] as Map,
            )
          : <String, dynamic>{};

      final parsed = <String, StudentSearchEntry>{};

      for (final student in rawEntries.entries) {
        if (student.value is! Map) {
          continue;
        }

        parsed[student.key] = StudentSearchEntry.fromMap(
          student.key,
          Map<String, dynamic>.from(
            student.value as Map,
          ),
        );
      }

      nextShards[shardId] = parsed;
    }

    nextShards.removeWhere((shardId, _) {
      if (!shardId.startsWith('shard_')) {
        return true;
      }

      final number = int.tryParse(
        shardId.substring('shard_'.length),
      );

      return number == null || number < 0 || number >= serverShardCount;
    });

    final updated = _StudentSearchDiskCache(
      schemaVersion: currentSchemaVersion,
      ownerUid: ownerUid,
      libraryId: libraryId,
      metaVersion: serverMetaVersion,
      shardCount: serverShardCount,
      shardVersions: serverShardVersions,
      shards: nextShards,
      lastServerCheckAt: DateTime.now(),
    );

    final key = _cacheKey(ownerUid, libraryId);
    _memory[key] = updated;

    await _writeDiskCache(updated);

    return StudentSearchLoadResult(
      entries: updated.allEntries,
      serverChecked: true,
      downloadedShardCount: changedShardIds.length,
      usedPersistentCache: existingValid,
    );
  }

  Future<void> _ensureIndex(String libraryId) async {
    final callable = _functions.httpsCallable(
      'ensureStudentSearchIndex',
    );

    await callable.call({
      'libraryId': libraryId,
    });
  }

  DocumentReference<Map<String, dynamic>> _metaRef(
    String uid,
    String libraryId,
  ) {
    return _indexRef(uid, libraryId).doc('meta');
  }

  DocumentReference<Map<String, dynamic>> _shardRef(
    String uid,
    String libraryId,
    String shardId,
  ) {
    return _indexRef(uid, libraryId).doc(shardId);
  }

  CollectionReference<Map<String, dynamic>> _indexRef(
    String uid,
    String libraryId,
  ) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('libraries')
        .doc(libraryId)
        .collection('student_search_index');
  }

  Future<File> _cacheFile({
    required String ownerUid,
    required String libraryId,
  }) async {
    final directory = await getApplicationSupportDirectory();

    final digest = sha256
        .convert(
          utf8.encode(
            '$ownerUid::$libraryId',
          ),
        )
        .toString();

    return File(
      '${directory.path}'
      '${Platform.pathSeparator}'
      'student_search_$digest.json',
    );
  }

  Future<_StudentSearchDiskCache?> _readDiskCache({
    required String ownerUid,
    required String libraryId,
  }) async {
    try {
      final file = await _cacheFile(
        ownerUid: ownerUid,
        libraryId: libraryId,
      );

      if (!await file.exists()) {
        return null;
      }

      final text = await file.readAsString();

      if (text.trim().isEmpty) {
        return null;
      }

      final decoded = jsonDecode(text);

      if (decoded is! Map) {
        return null;
      }

      final cache = _StudentSearchDiskCache.fromMap(
        Map<String, dynamic>.from(decoded),
      );

      if (cache.schemaVersion != currentSchemaVersion ||
          cache.ownerUid != ownerUid ||
          cache.libraryId != libraryId) {
        return null;
      }

      return cache;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskCache(
    _StudentSearchDiskCache cache,
  ) async {
    try {
      final file = await _cacheFile(
        ownerUid: cache.ownerUid,
        libraryId: cache.libraryId,
      );

      await file.parent.create(recursive: true);

      await file.writeAsString(
        jsonEncode(cache.toMap()),
        flush: true,
      );
    } catch (_) {
      // Local cache failure must never break student business logic.
    }
  }

  Map<String, int> _readShardVersions(
    dynamic value,
  ) {
    if (value is! Map) {
      return <String, int>{};
    }

    final map = Map<String, dynamic>.from(value);

    return {
      for (final entry in map.entries) entry.key: _intValue(entry.value),
    };
  }

  String _cacheKey(
    String ownerUid,
    String libraryId,
  ) {
    return '$ownerUid::$libraryId';
  }

  static int _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
