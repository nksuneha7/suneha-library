import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/owner_model.dart';
import '../repositories/owners_repository.dart';

class OwnersService {
  OwnersService({
    OwnersRepository? repository,
  }) : _repository = repository ?? OwnersRepository();

  final OwnersRepository _repository;

  Stream<List<OwnerModel>> watchOwners() {
    return _repository.watchOwners(limit: 50);
  }

  Future<OwnerPage> getOwnersPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _repository.getOwnersPage(
      limit: limit,
      startAfter: startAfter,
    );
  }

  Future<OwnerSummary> getOwnerSummary() {
    return _repository.getOwnerSummary();
  }

  Stream<OwnerModel?> watchOwner(String ownerUid) {
    return _repository.watchOwner(ownerUid);
  }

  Stream<OwnerAccountStatus> watchAccountStatus(String ownerUid) {
    return _repository.watchAccountStatus(ownerUid);
  }

  Future<void> blockOwner(String ownerUid, String reason) {
    return _repository.setBlocked(
      ownerUid: ownerUid,
      blocked: true,
      reason: reason,
    );
  }

  Future<void> unblockOwner(String ownerUid) {
    return _repository.setBlocked(
      ownerUid: ownerUid,
      blocked: false,
    );
  }
}
