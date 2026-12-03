// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

class ExplicitLoginDeviceVerificationStore {
  static const _key = 'suneha_pending_explicit_login_device_verification';

  Future<String?> read() async {
    final value = html.window.localStorage[_key];
    return value == null || value.trim().isEmpty ? null : value.trim();
  }

  Future<void> write(String value) async {
    html.window.localStorage[_key] = value;
  }

  Future<void> clear() async {
    html.window.localStorage.remove(_key);
  }
}
