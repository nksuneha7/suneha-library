import '../models/log_model.dart';
import '../repositories/logs_repository.dart';

class LogsService {
  LogsService({
    LogsRepository? repository,
  }) : _repository = repository ?? LogsRepository();

  final LogsRepository _repository;

  Stream<List<LogModel>> watchLogs({String? targetType}) {
    return _repository.watchLogs(targetType: targetType, limit: 100);
  }
}
