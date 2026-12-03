import 'owner_subscription_model.dart';

class SubscriptionHistoryModel extends OwnerSubscriptionModel {
  const SubscriptionHistoryModel({
    required super.id,
    required super.ownerUid,
    required super.planId,
    required super.planName,
    required super.previousPlanId,
    required super.studentLimit,
    required super.deviceLimit,
    required super.duration,
    required super.renewalType,
    required super.amount,
    required super.discount,
    required super.finalAmount,
    required super.startDate,
    required super.endDate,
    required super.graceEndDate,
    required super.autoRenew,
    required super.status,
    required super.paymentStatus,
    required super.createdBy,
    required super.updatedAt,
  });
}
