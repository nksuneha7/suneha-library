import 'package:flutter/material.dart';

/// Startup placeholders only: no sample account details or business values.
class StartupDashboardSkeleton extends StatelessWidget {
  const StartupDashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff8fbff),
      body: SafeArea(
        child: Semantics(
          label: 'Loading dashboard',
          liveRegion: true,
          child: ExcludeSemantics(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      _Placeholder(width: 48, height: 48),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Placeholder(width: 160, height: 18),
                            SizedBox(height: 10),
                            _Placeholder(width: 100, height: 12),
                          ],
                        ),
                      ),
                      _Placeholder(width: 32, height: 32),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const _Placeholder(height: 48),
                  const SizedBox(height: 20),
                  const _Placeholder(height: 90),
                  const SizedBox(height: 26),
                  const _Placeholder(width: 130, height: 18),
                  const SizedBox(height: 16),
                  _grid(),
                  const SizedBox(height: 26),
                  const _Placeholder(width: 150, height: 18),
                  const SizedBox(height: 16),
                  _grid(),
                  const SizedBox(height: 26),
                  const _Placeholder(width: 110, height: 18),
                  const SizedBox(height: 16),
                  const _Placeholder(height: 76),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _grid() => Column(
        children: List.generate(
          2,
          (index) => Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
            child: const Row(
              children: [
                Expanded(child: _SkeletonCard()),
                SizedBox(width: 12),
                Expanded(child: _SkeletonCard()),
              ],
            ),
          ),
        ),
      );
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xffe8edf5)),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Placeholder(width: 30, height: 30),
            SizedBox(height: 14),
            _Placeholder(width: 64, height: 20),
            SizedBox(height: 10),
            _Placeholder(width: 90, height: 12),
          ],
        ),
      );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xffe8edf5),
          borderRadius: BorderRadius.circular(12),
        ),
      );
}
