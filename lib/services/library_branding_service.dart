import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

class ReceiptBrandingData {
  const ReceiptBrandingData({
    required this.libraryName,
    this.logoBytes,
  });

  final String libraryName;
  final Uint8List? logoBytes;
}

/// Complete library metadata rendered on printable Desk QR attendance posters.
class LibraryPosterInfo {
  const LibraryPosterInfo({
    required this.libraryName,
    this.libraryCode = '',
    this.address = '',
    this.phone = '',
    this.timings = '',
    this.logoBytes,
  });

  final String libraryName;
  final String libraryCode;
  final String address;
  final String phone;
  final String timings;
  final Uint8List? logoBytes;

  String get initials {
    final parts = libraryName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList(growable: false);
    if (parts.isEmpty) return 'SL';
    return parts.map((p) => p[0].toUpperCase()).join();
  }
}

class LibraryBrandingService {
  LibraryBrandingService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _storage = storage ?? FirebaseStorage.instance;

  static const String libraryId = 'default_library';
  static const String poweredByFooter = 'Powered by Suneha Library';
  static const int maxLogoBytes = 1024 * 1024;
  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _quickLookupTimeout = Duration(seconds: 3);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  static String libraryDocumentPath(String uid) =>
      'users/$uid/libraries/$libraryId';

  static String profileDocumentPath(String uid) => 'users/$uid/profile/main';

  static String logoStoragePath(String uid) =>
      'users/$uid/libraries/$libraryId/branding/library_logo.jpg';

  static String resolveReceiptLibraryName({
    required String historicalLibraryName,
    required String currentLibraryName,
    required String fallbackLibraryName,
  }) {
    for (final value in [
      historicalLibraryName,
      currentLibraryName,
      fallbackLibraryName,
    ]) {
      final clean = value.trim();
      if (clean.isNotEmpty && clean != '-') return clean;
    }
    return 'Library';
  }

  Future<ReceiptBrandingData> loadReceiptBranding({
    required String historicalLibraryName,
    required String fallbackLibraryName,
  }) async {
    final uid = _requiredUid;
    try {
      final snapshot = await _firestore
          .doc(libraryDocumentPath(uid))
          .get(const GetOptions(source: Source.server))
          .timeout(_timeout);
      _ensureCurrentOwner(uid);

      final data = snapshot.data() ?? const <String, dynamic>{};
      final currentLibraryName = (data['libraryName'] ?? '').toString();
      final logoUrl = (data['logoUrl'] ?? '').toString().trim();
      final libraryName = resolveReceiptLibraryName(
        historicalLibraryName: historicalLibraryName,
        currentLibraryName: currentLibraryName,
        fallbackLibraryName: fallbackLibraryName,
      );

      Uint8List? logoBytes;
      if (logoUrl.isNotEmpty) {
        try {
          logoBytes = await _storage
              .refFromURL(logoUrl)
              .getData(maxLogoBytes)
              .timeout(_timeout);
          _ensureCurrentOwner(uid);
        } catch (error) {
          debugPrint('Library logo could not be loaded for receipt: $error');
        }
      }

      return ReceiptBrandingData(
        libraryName: libraryName,
        logoBytes: logoBytes,
      );
    } catch (error) {
      debugPrint('Library branding could not be loaded for receipt: $error');
      return ReceiptBrandingData(
        libraryName: resolveReceiptLibraryName(
          historicalLibraryName: historicalLibraryName,
          currentLibraryName: '',
          fallbackLibraryName: fallbackLibraryName,
        ),
      );
    }
  }

  /// Loads the current owner's configured library name from library/profile
  /// documents with a safe fallback so exports never hardcode another brand.
  Future<String> loadCurrentLibraryName({
    String fallbackLibraryName = 'Library',
  }) async {
    final uid = _auth.currentUser?.uid ?? '';
    if (uid.isEmpty) {
      return resolveReceiptLibraryName(
        historicalLibraryName: '',
        currentLibraryName: '',
        fallbackLibraryName: fallbackLibraryName,
      );
    }

    String libraryDocName = '';
    try {
      final librarySnap = await _firestore
          .doc(libraryDocumentPath(uid))
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(_quickLookupTimeout);
      if (_auth.currentUser?.uid == uid) {
        libraryDocName = (librarySnap.data()?['libraryName'] ?? '').toString();
      }
    } catch (_) {}

    final cleanLibraryName = libraryDocName.trim();
    if (cleanLibraryName.isNotEmpty && cleanLibraryName != '-') {
      return cleanLibraryName;
    }

    try {
      final profileSnap = await _firestore
          .doc(profileDocumentPath(uid))
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(_quickLookupTimeout);
      if (_auth.currentUser?.uid == uid) {
        final profileName =
            (profileSnap.data()?['libraryName'] ?? '').toString();
        return resolveReceiptLibraryName(
          historicalLibraryName: '',
          currentLibraryName: profileName,
          fallbackLibraryName: fallbackLibraryName,
        );
      }
    } catch (_) {}

    return resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: '',
      fallbackLibraryName: fallbackLibraryName,
    );
  }

  /// Safely loads the bundled Suneha Library open-book crest for poster fallback.
  static Future<Uint8List?> loadBrandCrestBytes() async {
    try {
      final data = await rootBundle.load('assets/sunehalibicon.png');
      return data.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Loads complete library identity & contact details for Desk QR posters.
  Future<LibraryPosterInfo> loadPosterInfo({
    String fallbackLibraryName = 'Suneha Library',
  }) async {
    final uid = _auth.currentUser?.uid ?? '';
    if (uid.isEmpty) {
      return LibraryPosterInfo(libraryName: fallbackLibraryName);
    }

    String firstNonEmpty(Iterable<dynamic> candidates) {
      for (final item in candidates) {
        final text = (item ?? '').toString().trim();
        if (text.isNotEmpty && text != '-') return text;
      }
      return '';
    }

    String joinUniqueParts(Iterable<String> parts) {
      final cleaned = <String>[];
      final seen = <String>{};
      for (final raw in parts) {
        final t = raw.trim();
        if (t.isEmpty) continue;
        if (seen.add(t.toLowerCase())) cleaned.add(t);
      }
      return cleaned.join(', ');
    }

    Map<String, dynamic> readAddressMap(Map<String, dynamic> src) {
      final raw = src['address'];
      if (raw is Map) return Map<String, dynamic>.from(raw);
      return const <String, dynamic>{};
    }

    Future<Map<String, dynamic>> safeRead(
      DocumentReference<Map<String, dynamic>> ref,
    ) async {
      try {
        final snap = await ref
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(_quickLookupTimeout);
        if (_auth.currentUser?.uid != uid) return const <String, dynamic>{};
        return snap.data() ?? const <String, dynamic>{};
      } catch (_) {
        return const <String, dynamic>{};
      }
    }

    final docs = await Future.wait<Map<String, dynamic>>([
      safeRead(_firestore.doc(libraryDocumentPath(uid))),
      safeRead(_firestore.doc(profileDocumentPath(uid))),
      safeRead(_firestore.doc('users/$uid')),
      safeRead(_firestore
          .doc('${libraryDocumentPath(uid)}/student_app_config/listing')),
    ]);

    final libData = docs[0];
    final profData = docs[1];
    final userData = docs[2];
    final cfgData = docs[3];

    final libraryName = firstNonEmpty([
      libData['libraryName'],
      profData['libraryName'],
      cfgData['name'],
      userData['libraryName'],
      fallbackLibraryName,
    ]);

    final libraryCode = firstNonEmpty([
      libData['libraryCode'],
      profData['libraryCode'],
      cfgData['libraryCode'],
      userData['libraryCode'],
      profData['username'],
      libData['username'],
      userData['username'],
      userData['userId'],
    ]);

    final libAddr = readAddressMap(libData);
    final profAddr = readAddressMap(profData);
    final userAddr = readAddressMap(userData);

    final street = firstNonEmpty([
      cfgData['address'],
      libAddr['street'],
      profAddr['street'],
      libAddr['line1'],
      profAddr['line1'],
      libData['address'] is String ? libData['address'] : '',
      profData['address'] is String ? profData['address'] : '',
      userData['address'] is String ? userData['address'] : '',
    ]);
    final town = firstNonEmpty([
      cfgData['city'],
      libAddr['town'],
      profAddr['town'],
      userAddr['town'],
      libAddr['village'],
      profAddr['village'],
      userAddr['village'],
      libData['town'],
      profData['town'],
      libData['village'],
      profData['village'],
      userData['village'],
    ]);
    final district = firstNonEmpty([
      libAddr['district'],
      profAddr['district'],
      userAddr['district'],
      libData['district'],
      profData['district'],
      userData['district'],
    ]);
    final state = firstNonEmpty([
      cfgData['state'],
      libAddr['state'],
      profAddr['state'],
      userAddr['state'],
      libData['state'],
      profData['state'],
      userData['state'],
    ]);
    final pincode = firstNonEmpty([
      cfgData['pincode'],
      libAddr['pincode'],
      profAddr['pincode'],
      libData['pincode'],
      profData['pincode'],
    ]);
    final fullAddress = joinUniqueParts([
      street,
      town,
      district,
      state,
      if (pincode.isNotEmpty) pincode,
    ]);

    final phone = firstNonEmpty([
      cfgData['contactPhone'],
      cfgData['phone'],
      profData['phone'],
      libData['phone'],
      userData['phone'],
      profData['mobile'],
      libData['mobile'],
      userData['mobile'],
    ]);

    final timings = firstNonEmpty([
      cfgData['timings'],
      libData['timings'],
      profData['timings'],
    ]);

    final logoUrl = firstNonEmpty([
      libData['logoUrl'],
      profData['logoUrl'],
    ]);
    Uint8List? logoBytes;
    if (logoUrl.isNotEmpty) {
      try {
        logoBytes = await _storage
            .refFromURL(logoUrl)
            .getData(maxLogoBytes)
            .timeout(_timeout);
        _ensureCurrentOwner(uid);
      } catch (error) {
        debugPrint('Library logo could not be loaded for QR poster: $error');
      }
    }

    return LibraryPosterInfo(
      libraryName: libraryName.isEmpty ? fallbackLibraryName : libraryName,
      libraryCode: libraryCode,
      address: fullAddress,
      phone: phone,
      timings: timings,
      logoBytes: logoBytes,
    );
  }

  Future<String> uploadLogo(File file) async {
    final uid = _requiredUid;
    final length = await file.length();
    if (length <= 0 || length > maxLogoBytes) {
      throw StateError('Library logo must be a valid image under 1 MB.');
    }

    final reference = _storage.ref().child(logoStoragePath(uid));
    await reference
        .putFile(
          file,
          SettableMetadata(contentType: 'image/jpeg'),
        )
        .timeout(_timeout);
    _ensureCurrentOwner(uid);

    final logoUrl = await reference.getDownloadURL().timeout(_timeout);
    _ensureCurrentOwner(uid);
    await _firestore.doc(libraryDocumentPath(uid)).update({
      'logoUrl': logoUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    }).timeout(_timeout);
    return logoUrl;
  }

  Future<void> removeLogo() async {
    final uid = _requiredUid;
    await _firestore.doc(libraryDocumentPath(uid)).update({
      'logoUrl': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    }).timeout(_timeout);
    _ensureCurrentOwner(uid);

    try {
      await _storage
          .ref()
          .child(logoStoragePath(uid))
          .delete()
          .timeout(_timeout);
    } on FirebaseException catch (error) {
      if (error.code != 'object-not-found') {
        debugPrint('Removed logo URL, but Storage cleanup failed: $error');
      }
    } catch (error) {
      debugPrint('Removed logo URL, but Storage cleanup failed: $error');
    }
  }

  String get _requiredUid {
    final uid = _auth.currentUser?.uid ?? '';
    if (uid.isEmpty) throw StateError('No authenticated owner.');
    return uid;
  }

  void _ensureCurrentOwner(String uid) {
    if (_auth.currentUser?.uid != uid) {
      throw StateError('Owner session changed. Please retry.');
    }
  }
}
