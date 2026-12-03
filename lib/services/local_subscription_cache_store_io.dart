import 'dart:io';

import 'package:path_provider/path_provider.dart';

class LocalSubscriptionCacheStore {
  static const _fileName = 'subscription_cache.json';

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}$_fileName');
  }

  Future<String?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final value = await file.readAsString();
    return value.trim().isEmpty ? null : value;
  }

  Future<void> write(String value) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(value, flush: true);
  }

  Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) {
      await file.delete();
    }
  }
}
