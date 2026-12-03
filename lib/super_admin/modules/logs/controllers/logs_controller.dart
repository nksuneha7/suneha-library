import '../models/log_model.dart';
import '../services/logs_service.dart';

class LogsController {
  LogsController({
    LogsService? service,
  }) : _service = service ?? LogsService();

  final LogsService _service;

  Stream<List<LogModel>> watchLogs({String? targetType}) {
    return _service.watchLogs(targetType: targetType);
  }
}
