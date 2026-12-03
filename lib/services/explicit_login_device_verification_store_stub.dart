class ExplicitLoginDeviceVerificationStore {
  String? _value;

  Future<String?> read() async => _value;

  Future<void> write(String value) async {
    _value = value;
  }

  Future<void> clear() async {
    _value = null;
  }
}
