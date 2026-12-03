import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../controllers/subscriptions_controller.dart';
import '../models/owner_subscription_model.dart';
import '../widgets/subscription_card.dart';
import 'assign_plan_screen.dart';
import 'subscription_details_screen.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  static const int _pageSize = 25;

  final SubscriptionsController _controller = SubscriptionsController();
  final List<OwnerSubscriptionModel> _subscriptions = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  String? _statusFilter;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadSubscriptions(refresh: true);
  }

  Future<void> _loadSubscriptions({bool refresh = false}) async {
    if (_isLoading || _isLoadingMore) return;

    setState(() {
      if (refresh) {
        _isLoading = true;
        _loadError = null;
        _hasMore = true;
        _lastDocument = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await _controller.getSubscriptionsPage(
        status: _statusFilter,
        limit: _pageSize,
        startAfter: refresh ? null : _lastDocument,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) {
          _subscriptions
            ..clear()
            ..addAll(page.subscriptions);
        } else {
          final existingIds =
              _subscriptions.map((subscription) => subscription.id).toSet();
          _subscriptions.addAll(
            page.subscriptions.where(
              (subscription) => !existingIds.contains(subscription.id),
            ),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Subscriptions could not be loaded.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  void _setStatusFilter(String? status) {
    if (_statusFilter == status) return;
    setState(() => _statusFilter = status);
    _loadSubscriptions(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final subscriptions = _subscriptions;

    return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'super_admin_assign_subscription',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AssignPlanScreen()),
              );
              if (!mounted) return;
              await _loadSubscriptions(refresh: true);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Assign Plan'),
          ),
      body: RefreshIndicator(
        onRefresh: () => _loadSubscriptions(refresh: true),
        child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Subscriptions',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage trial, active, expired and blocked subscriptions.',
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
                    onTap: () => _setStatusFilter(null),
                  ),
                  for (final status in ['trial', 'active', 'expired', 'blocked'])
                    _FilterChip(
                      label: status,
                      selected: _statusFilter == status,
                      onTap: () => _setStatusFilter(status),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_loadError != null)
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        Text(_loadError!),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => _loadSubscriptions(refresh: true),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (subscriptions.isEmpty)
                const Card(
                  elevation: 0,
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('No subscriptions found.'),
                  ),
                )
              else
                for (final subscription in subscriptions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SubscriptionCard(
                      subscription: subscription,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SubscriptionDetailsScreen(
                              subscription: subscription,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              if (_hasMore && !_isLoading && _loadError == null) ...[
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _isLoadingMore
                        ? null
                        : () => _loadSubscriptions(refresh: false),
                    child: _isLoadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Load More'),
                  ),
                ),
              ],
              const SizedBox(height: 80),
            ],
          ),
      ),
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
