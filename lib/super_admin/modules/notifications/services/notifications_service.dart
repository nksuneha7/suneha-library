import '../models/notification_model.dart';
import '../repositories/notifications_repository.dart';

class NotificationsService {
  NotificationsService({
    NotificationsRepository? repository,
  }) : _repository = repository ?? NotificationsRepository();

  final NotificationsRepository _repository;

  Stream<List<NotificationModel>> watchNotifications() {
    return _repository.watchNotifications(limit: 50);
  }

  Future<void> createNotification(NotificationWriteRequest request) {
    if (request.title.trim().isEmpty) {
      throw Exception('Title required.');
    }
    if (request.message.trim().isEmpty) {
      throw Exception('Message required.');
    }
    if (request.target == 'selected' && request.selectedOwnerUids.isEmpty) {
      throw Exception('Owner UIDs are required for the selected target.');
    }
    return _repository.createNotification(request);
  }
}
