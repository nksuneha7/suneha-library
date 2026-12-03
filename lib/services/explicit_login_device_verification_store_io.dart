import 'dart:io';

import 'package:path_provider/path_provider.dart';

class ExplicitLoginDeviceVerificationStore {
  static const _fileName = 'pending_explicit_login_device_verification';

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}$_fileName');
  }

  Future<File> _tempFile() async {
    final file = await _file();
    return File('${file.path}.tmp');
  }

  Future<String?> read() async {
    final file = await _file();

    if (await file.exists()) {
      final value = (await file.readAsString()).trim();
      if (value.isNotEmpty) return value;
    }

    final tempFile = await _tempFile();
    if (await tempFile.exists()) {
      final value = (await tempFile.readAsString()).trim();
      if (value.isNotEmpty) return value;
    }

    return null;
  }

  Future<void> write(String value) async {
    final file = await _file();
    final tempFile = await _tempFile();

    await file.parent.create(recursive: true);

    await tempFile.writeAsString(value, flush: true);

    if (await file.exists()) {
      await file.delete();
    }

    await tempFile.rename(file.path);
  }

  Future<void> clear() async {
    final tempFile = await _tempFile();
    if (await tempFile.exists()) {
      await tempFile.delete();
    }

    final file = await _file();
    if (await file.exists()) {
      await file.delete();
    }
  }
}