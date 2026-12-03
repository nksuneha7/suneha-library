import '../models/subscription_request_model.dart';
import '../repositories/subscription_requests_repository.dart';

class SubscriptionRequestsController {
  SubscriptionRequestsController({
    SubscriptionRequestsRepository? repository,
  }) : _repository = repository ?? SubscriptionRequestsRepository();

  final SubscriptionRequestsRepository _repository;

  Stream<List<SubscriptionRequestModel>> watchRequests({
    String? status,
    int limit = 50,
  }) {
    return _repository.watchRequests(status: status, limit: limit);
  }

  Future<void> approveRequest({
    required SubscriptionRequestModel request,
    required SubscriptionApprovalInput input,
  }) {
    return _repository.approveRequest(request: request, input: input);
  }

  Future<void> rejectRequest({
    required SubscriptionRequestModel request,
    required SubscriptionRejectInput input,
  }) {
    return _repository.rejectRequest(request: request, input: input);
  }

  Future<void> markNeedsReview({
    required SubscriptionRequestModel request,
    required String note,
  }) {
    return _repository.markNeedsReview(request: request, note: note);
  }
}
