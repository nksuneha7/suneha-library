// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

class PendingExpenseSubmissionStore {
  static const _key = 'suneha_pending_expense_submission';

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
