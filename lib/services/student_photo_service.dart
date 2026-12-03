import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

class StudentPhotoService {
  StudentPhotoService._();

  static final StudentPhotoService instance = StudentPhotoService._();

  static const int _firstMaxSize = 720;
  static const int _secondMaxSize = 600;

  static const int _firstQuality = 68;
  static const int _secondQuality = 52;

  static const int _targetBytes = 250 * 1024; // About 250 KB

  Future<File> prepareForUpload(File sourceFile) async {
    if (!await sourceFile.exists()) {
      throw Exception('Selected photo file not found.');
    }

    final tempDir = await getTemporaryDirectory();

    final firstPath =
        '${tempDir.path}/student_photo_${DateTime.now().microsecondsSinceEpoch}_1.jpg';

    final firstCompressed = await FlutterImageCompress.compressAndGetFile(
      sourceFile.path,
      firstPath,
      quality: _firstQuality,
      minWidth: _firstMaxSize,
      minHeight: _firstMaxSize,
      format: CompressFormat.jpeg,
      keepExif: false,
    );

    if (firstCompressed == null) {
      throw Exception('Photo compression failed.');
    }

    final firstFile = File(firstCompressed.path);
    final firstLength = await firstFile.length();

    if (firstLength <= _targetBytes) {
      return firstFile;
    }

    final secondPath =
        '${tempDir.path}/student_photo_${DateTime.now().microsecondsSinceEpoch}_2.jpg';

    final secondCompressed = await FlutterImageCompress.compressAndGetFile(
      firstFile.path,
      secondPath,
      quality: _secondQuality,
      minWidth: _secondMaxSize,
      minHeight: _secondMaxSize,
      format: CompressFormat.jpeg,
      keepExif: false,
    );

    if (secondCompressed == null) {
      return firstFile;
    }

    final secondFile = File(secondCompressed.path);

    try {
      if (await firstFile.exists()) {
        await firstFile.delete();
      }
    } catch (_) {}

    return secondFile;
  }
}
