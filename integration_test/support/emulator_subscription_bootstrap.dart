import 'dart:convert';

import 'package:flutter/foundation.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;

Future<void> seedActiveSubscription({
  required String emulatorHost,
  required String ownerUid,
  required String email,
}) async {
  try {
    final response = await http.post(
      Uri.parse('http://$emulatorHost:9199/bootstrap'),
      headers: const {'Content-Type': 'text/plain;charset=UTF-8'},
      body: jsonEncode({'uid': ownerUid, 'email': email}),
    );
    if (response.statusCode != 200) {
      throw StateError(
        'Emulator fixture bootstrap failed (${response.statusCode}): '
        '${response.body}',
      );
    }
  } on http.ClientException {
    if (!kIsWeb) rethrow;
    // The local bootstrap response has no CORS headers. A simple POST is still
    // delivered; the caller confirms success by reading the emulator fixture.
  }
}
