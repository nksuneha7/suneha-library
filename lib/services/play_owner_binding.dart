import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Stable, domain-separated account ID; never sends the raw owner UID to Play.
String playOwnerBinding(String uid) {
  if (uid.isEmpty) throw ArgumentError.value(uid, 'uid', 'Owner required.');
  return sha256.convert(utf8.encode('suneha-play-owner-v1:$uid')).toString();
}
