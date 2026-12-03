import 'package:flutter/material.dart';

import '../controllers/support_controller.dart';
import '../models/support_ticket_model.dart';
import '../widgets/support_ticket_card.dart';
import 'ticket_details_screen.dart';

class SupportTicketsScreen extends StatefulWidget {
  const SupportTicketsScreen({super.key});

  @override
  State<SupportTicketsScreen> createState() => _SupportTicketsScreenState();
}

class _SupportTicketsScreenState extends State<SupportTicketsScreen> {
  final SupportController _controller = SupportController();
  String? _statusFilter;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SupportTicketModel>>(
      stream: _controller.watchTickets(status: _statusFilter),
      builder: (context, snapshot) {
        final tickets = snapshot.data ?? const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Support Tickets',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              'Reply to owners and manage ticket status.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                _FilterChip(
                  label: 'All',
                  selected: _statusFilter == null,
                  onTap: () => setState(() => _statusFilter = null),
                ),
                for (final status in ['open', 'pending', 'closed'])
                  _FilterChip(
                    label: status,
                    selected: _statusFilter == status,
                    onTap: () => setState(() => _statusFilter = status),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (tickets.isEmpty)
              const Card(
                elevation: 0,
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('No support tickets found.'),
                ),
              )
            else
              for (final ticket in tickets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SupportTicketCard(
                    ticket: ticket,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TicketDetailsScreen(ticket: ticket),
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
