import '../models/support_ticket_model.dart';
import '../services/support_service.dart';

class SupportController {
  SupportController({
    SupportService? service,
  }) : _service = service ?? SupportService();

  final SupportService _service;

  Stream<List<SupportTicketModel>> watchTickets({String? status}) {
    return _service.watchTickets(status: status);
  }

  Future<void> updateTicket({
    required String ticketId,
    required String status,
    required String priority,
    required String adminReply,
  }) {
    return _service.updateTicket(
      ticketId: ticketId,
      status: status,
      priority: priority,
      adminReply: adminReply,
    );
  }
}
