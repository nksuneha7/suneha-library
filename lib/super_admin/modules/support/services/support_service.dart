import '../models/support_ticket_model.dart';
import '../repositories/support_repository.dart';

class SupportService {
  SupportService({
    SupportRepository? repository,
  }) : _repository = repository ?? SupportRepository();

  final SupportRepository _repository;

  Stream<List<SupportTicketModel>> watchTickets({String? status}) {
    return _repository.watchTickets(status: status, limit: 50);
  }

  Future<void> updateTicket({
    required String ticketId,
    required String status,
    required String priority,
    required String adminReply,
  }) {
    if (ticketId.trim().isEmpty) {
      throw Exception('Ticket ID missing.');
    }
    return _repository.updateTicket(
      ticketId: ticketId,
      status: status,
      priority: priority,
      adminReply: adminReply,
    );
  }
}
