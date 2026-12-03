// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

class CrashInstallIdStore {
  static const _key = 'suneha_crash_install_id';
  Future<String?> read() async => html.window.localStorage[_key];
  Future<void> write(String value) async =>
      html.window.localStorage[_key] = value;
}
