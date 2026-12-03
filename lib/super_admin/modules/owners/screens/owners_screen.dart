import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../controllers/owners_controller.dart';
import '../models/owner_model.dart';
import '../widgets/owner_card.dart';
import 'owner_details_screen.dart';

class OwnersScreen extends StatefulWidget {
  const OwnersScreen({super.key});

  @override
  State<OwnersScreen> createState() => _OwnersScreenState();
}

class _OwnersScreenState extends State<OwnersScreen> {
  static const int _pageSize = 25;

  final OwnersController _controller = OwnersController();
  final TextEditingController _searchController = TextEditingController();
  final List<OwnerModel> _owners = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  String _query = '';
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _loadError;
  OwnerSummary? _summary;

  @override
  void initState() {
    super.initState();
    _loadOwners(refresh: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadOwners({bool refresh = false}) async {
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
      final page = await _controller.getOwnersPage(
        limit: _pageSize,
        startAfter: refresh ? null : _lastDocument,
      );
      final summary =
          refresh ? await _controller.getOwnerSummary() : _summary;

      if (!mounted) return;
      setState(() {
        if (refresh) {
          _owners
            ..clear()
            ..addAll(page.owners);
        } else {
          final existingIds = _owners.map((owner) => owner.uid).toSet();
          _owners.addAll(
            page.owners.where((owner) => !existingIds.contains(owner.uid)),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _summary = summary;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Owners could not be loaded.';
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

  @override
  Widget build(BuildContext context) {
    final owners = _owners;
    final filtered = owners.where((owner) => owner.matches(_query)).toList();

    return RefreshIndicator(
      onRefresh: () => _loadOwners(refresh: true),
      child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 104),
          children: [
          _OwnersHeader(
            total: _summary?.totalOwners ?? owners.length,
            visible: filtered.length,
          ),
            const SizedBox(height: 16),
            TextField(
              controller: _searchController,
              cursorColor: const Color(0xff0284c7),
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white,
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xff0284c7),
                ),
                suffixIcon: _query.trim().isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                hintText: 'Search name, phone, email, library',
                hintStyle: const TextStyle(
                  color: Color(0xff64748b),
                  fontWeight: FontWeight.w600,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: Color(0xffdbeafe)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(
                    color: Color(0xff38bdf8),
                    width: 1.4,
                  ),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onChanged: (value) {
                setState(() => _query = value);
              },
            ),
            const SizedBox(height: 18),
          if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
          else if (_loadError != null)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xfffecaca)),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xffef4444),
                    size: 34,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _loadError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xffb91c1c),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => _loadOwners(refresh: true),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
            else if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xffdbeafe)),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.manage_search_rounded,
                      color: Color(0xff0284c7),
                      size: 34,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'No owners found.',
                      style: TextStyle(
                        color: Color(0xff0f172a),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final owner in filtered)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OwnerCard(
                    owner: owner,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => OwnerDetailsScreen(
                            ownerUid: owner.uid,
                          ),
                        ),
                      );
                    },
                  ),
                ),
          if (_hasMore &&
              !_isLoading &&
              _loadError == null &&
              _query.trim().isEmpty) ...[
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _isLoadingMore
                    ? null
                    : () => _loadOwners(refresh: false),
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
          ],
        ),
    );
  }
}

class _OwnersHeader extends StatelessWidget {
  final int total;
  final int visible;

  const _OwnersHeader({
    required this.total,
    required this.visible,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe0f2fe), Color(0xffeff6ff)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xffbae6fd)),
        boxShadow: [
          BoxShadow(
            blurRadius: 18,
            offset: const Offset(0, 8),
            color: Colors.black.withValues(alpha: 0.05),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.groups_2_rounded,
              color: Color(0xff0284c7),
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Library Owners',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xff0f172a),
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Search, inspect and control owner accounts.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.blueGrey.shade600,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xffdbeafe)),
            ),
            child: Column(
              children: [
                Text(
                  '$visible',
                  style: const TextStyle(
                    color: Color(0xff0369a1),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'of $total',
                  style: const TextStyle(
                    color: Color(0xff64748b),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
