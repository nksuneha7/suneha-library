import '../models/app_settings_model.dart';
import '../repositories/app_control_repository.dart';

class AppControlService {
  AppControlService({
    AppControlRepository? repository,
  }) : _repository = repository ?? AppControlRepository();

  final AppControlRepository _repository;

  Stream<AppSettingsModel> watchSettings() {
    return _repository.watchSettings();
  }

  Future<void> updateSettings(AppSettingsModel settings) {
    return _repository.updateSettings(settings);
  }
}
