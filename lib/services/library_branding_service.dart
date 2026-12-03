import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

class ReceiptBrandingData {
  const ReceiptBrandingData({
    required this.libraryName,
    this.logoBytes,
  });

  final String libraryName;
  final Uint8List? logoBytes;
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
