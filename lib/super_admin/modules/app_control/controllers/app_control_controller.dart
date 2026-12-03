import '../models/app_settings_model.dart';
import '../services/app_control_service.dart';

class AppControlController {
  AppControlController({
    AppControlService? service,
  }) : _service = service ?? AppControlService();

  final AppControlService _service;

  Stream<AppSettingsModel> watchSettings() {
    return _service.watchSettings();
  }

  Future<void> updateSettings(AppSettingsModel settings) {
    return _service.updateSettings(settings);
  }
}
