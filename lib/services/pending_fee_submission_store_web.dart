// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:html' as html;

class PendingFeeSubmissionStore {
  static const _key = 'suneha_pending_fee_submissions';

  Future<String?> read() async {
    final value = html.window.localStorage[_key];
    return value == null || value.trim().isEmpty ? null : value;
  }

  Future<void> write(String value) async {
    html.window.localStorage[_key] = value;
  }

  Future<void> clear() async {
    html.window.localStorage.remove(_key);
  }
}
