import '../models/notification_model.dart';
import '../services/notifications_service.dart';

class NotificationsController {
  NotificationsController({
    NotificationsService? service,
  }) : _service = service ?? NotificationsService();

  final NotificationsService _service;

  Stream<List<NotificationModel>> watchNotifications() {
    return _service.watchNotifications();
  }

  Future<void> createNotification(NotificationWriteRequest request) {
    return _service.createNotification(request);
  }
}
