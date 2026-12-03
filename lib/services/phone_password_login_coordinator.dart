class StalePhoneLoginException implements Exception {
  const StalePhoneLoginException();
}

class PhonePasswordLoginCoordinator<T> {
  int _requestVersion = 0;

  void invalidate() {
    _requestVersion++;
  }

  Future<T> login({
    required String phone,
    required String password,
    required Future<String> Function(String phone, String password)
        requestCustomToken,
    required Future<T> Function(String customToken) signInWithCustomToken,
  }) async {
    final requestVersion = ++_requestVersion;
    final customToken = await requestCustomToken(phone, password);
    if (requestVersion != _requestVersion) {
      throw const StalePhoneLoginException();
    }
    return signInWithCustomToken(customToken);
  }
}
