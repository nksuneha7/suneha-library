import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/owner_model.dart';
import '../services/owners_service.dart';

class OwnersController {
  OwnersController({
    OwnersService? service,
  }) : _service = service ?? OwnersService();

  final OwnersService _service;

  Stream<List<OwnerModel>> watchOwners() {
    return _service.watchOwners();
  }

  Future<OwnerPage> getOwnersPage({
    int limit = 25,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) {
    return _service.getOwnersPage(
      limit: limit,
      startAfter: startAfter,
    );
  }

  Future<OwnerSummary> getOwnerSummary() {
    return _service.getOwnerSummary();
  }

  Stream<OwnerModel?> watchOwner(String ownerUid) {
    return _service.watchOwner(ownerUid);
  }

  Stream<OwnerAccountStatus> watchAccountStatus(String ownerUid) {
    return _service.watchAccountStatus(ownerUid);
  }

  Future<void> blockOwner(String ownerUid, String reason) {
    return _service.blockOwner(ownerUid, reason);
  }

  Future<void> unblockOwner(String ownerUid) {
    return _service.unblockOwner(ownerUid);
  }
}
