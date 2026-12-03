import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../services/user_app_control_service.dart';
import '../repositories/subscription_warning_settings_repository.dart';

class SubscriptionWarningSettingsController extends ChangeNotifier {
  SubscriptionWarningSettingsController({
    SubscriptionWarningSettingsDataSource? repository,
  }) : _repository = repository ?? SubscriptionWarningSettingsRepository();

  final SubscriptionWarningSettingsDataSource _repository;

  StreamSubscription<UserAppControlConfig>? _subscription;
  Future<void>? _saveInFlight;
  bool _started = false;
  bool _disposed = false;
  bool _isLoading = true;
  bool _isSaving = false;
  int _savedDays = UserAppControlConfig.defaultSubscriptionExpiryWarningDays;
  String _draftText =
      '${UserAppControlConfig.defaultSubscriptionExpiryWarningDays}';
  bool _usesFallback = true;
  DateTime? _updatedAt;
  String? _loadError;
  String? _saveError;

  bool get isLoading => _isLoading;
  bool get isSaving => _isSaving;
  int get savedDays => _savedDays;
  String get draftText => _draftText;
  int? get draftDays => int.tryParse(_draftText.trim());
  bool get usesFallback => _usesFallback;
  DateTime? get updatedAt => _updatedAt;
  String? get loadError => _loadError;
  String? get saveError => _saveError;
  String? get validationError => validateWarningDays(_draftText);
  bool get hasUnsavedChanges =>
      validationError == null && draftDays != _savedDays;
  bool get canSave => hasUnsavedChanges && !_isSaving;

  void start() {
    if (_started) return;
    _started = true;
    _subscription = _repository.watchSettings().listen(
      _applyRemoteConfig,
      onError: (Object _) {
        if (_disposed) return;
        _isLoading = false;
        _loadError = 'Expiry warning settings could not be loaded.';
        notifyListeners();
      },
    );
  }

  void retry() {
    if (_disposed) return;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _started = false;
    _isLoading = true;
    _loadError = null;
    notifyListeners();
    start();
  }

  void _applyRemoteConfig(UserAppControlConfig config) {
    if (_disposed) return;
    final preserveDraft = hasUnsavedChanges || _isSaving;
    _savedDays = config.subscriptionExpiryWarningDays;
    if (!preserveDraft) {
      _draftText = '$_savedDays';
    }
    _usesFallback = config.usesDefaultSubscriptionExpiryWarningDays;
    _updatedAt = config.updatedAt;
    _isLoading = false;
    _loadError = null;
    notifyListeners();
  }

  void setDraftText(String value) {
    if (_disposed || value == _draftText) return;
    _draftText = value;
    _saveError = null;
    notifyListeners();
  }

  void selectPreset(int days) {
    if (days < 1 || days > 30) return;
    setDraftText('$days');
  }

  void resetToDefault() {
    selectPreset(UserAppControlConfig.defaultSubscriptionExpiryWarningDays);
  }

  Future<void> save() {
    final inFlight = _saveInFlight;
    if (inFlight != null) return inFlight;
    if (!canSave) return Future.value();

    final days = draftDays!;
    late final Future<void> tracked;
    _isSaving = true;
    _saveError = null;
    notifyListeners();
    tracked = _repository.updateWarningDays(days).then((_) {
      if (_disposed) return;
      _savedDays = days;
      _draftText = '$days';
      _usesFallback = false;
    }).catchError((Object error) {
      if (!_disposed) {
        _saveError = 'Changes could not be saved. Please try again.';
      }
      throw error;
    }).whenComplete(() {
      if (!_disposed) {
        _isSaving = false;
        notifyListeners();
      }
      if (identical(_saveInFlight, tracked)) {
        _saveInFlight = null;
      }
    });
    _saveInFlight = tracked;
    return tracked;
  }

  static String? validateWarningDays(String value) {
    final clean = value.trim();
    if (clean.isEmpty) return 'Enter a warning period from 1 to 30 days.';
    final parsed = int.tryParse(clean);
    if (parsed == null) return 'Use a whole number from 1 to 30.';
    if (parsed < 1 || parsed > 30) {
      return 'Warning period must be between 1 and 30 days.';
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
