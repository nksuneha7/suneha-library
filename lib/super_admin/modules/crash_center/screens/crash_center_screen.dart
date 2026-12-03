import 'package:flutter/material.dart';

import '../../../../services/crash_reporting/crash_report_payload.dart';
import '../../../../services/crash_reporting/crash_source_location.dart';
import '../controllers/crash_center_controller.dart';
import '../models/crash_center_models.dart';
import '../widgets/crash_status_badge.dart';

class CrashCenterScreen extends StatefulWidget {
  final CrashCenterController? controller;

  const CrashCenterScreen({super.key, this.controller});

  @override
  State<CrashCenterScreen> createState() => _CrashCenterScreenState();
}

class _CrashCenterScreenState extends State<CrashCenterScreen> {
  late final CrashCenterController _controller;
  late final bool _ownsController;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? CrashCenterController();
    _search.addListener(_refreshSearch);
    _controller.loadInitial();
  }

  void _refreshSearch() => setState(() {});

  @override
  void dispose() {
    _search
      ..removeListener(_refreshSearch)
      ..dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff7f5ff),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return RefreshIndicator(
              onRefresh: _controller.loadInitial,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final horizontal = constraints.maxWidth < 480 ? 14.0 : 22.0;
                  return ListView(
                    key: const Key('crash-center-list'),
                    padding:
                        EdgeInsets.fromLTRB(horizontal, 18, horizontal, 100),
                    children: [
                      const _Header(),
                      const SizedBox(height: 18),
                      _Metrics(counts: _controller.counts),
                      const SizedBox(height: 18),
                      _Toolbar(
                        controller: _controller,
                        searchController: _search,
                      ),
                      const SizedBox(height: 14),
                      _body(constraints.maxWidth),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _body(double width) {
    if (_controller.loading) {
      return const _StateCard(
        key: Key('crash-loading'),
        child: CircularProgressIndicator(),
      );
    }
    if (_controller.error != null && _controller.reports.isEmpty) {
      return _StateCard(
        key: const Key('crash-error'),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_rounded,
                size: 38, color: Color(0xffdc2626)),
            const SizedBox(height: 10),
            const Text('Crash reports could not be loaded.'),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _controller.loadInitial,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final query = _search.text.trim().toLowerCase();
    final reports = _controller.reports.where((item) {
      if (query.isEmpty) return true;
      final report = item.report;
      return '${report.errorType} ${report.errorMessage} ${report.deviceDisplayName} '
              '${report.ownerUid} ${report.appVersion} ${report.screenName} ${report.moduleName}'
          .toLowerCase()
          .contains(query);
    }).toList(growable: false);
    if (reports.isEmpty) {
      return const _StateCard(
        key: Key('crash-empty'),
        child: Column(
          children: [
            Icon(Icons.health_and_safety_outlined,
                size: 42, color: Color(0xff16a34a)),
            SizedBox(height: 10),
            Text('No crash reports match these filters.'),
          ],
        ),
      );
    }
    return Column(
      children: [
        if (width >= 900)
          _DesktopTable(reports: reports, onOpen: _openDetails)
        else
          for (final report in reports)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child:
                  _CrashCard(record: report, onTap: () => _openDetails(report)),
            ),
        if (_controller.hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: OutlinedButton.icon(
              key: const Key('crash-load-more'),
              onPressed: _controller.loadingMore ? null : _controller.loadMore,
              icon: _controller.loadingMore
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.expand_more_rounded),
              label: Text(_controller.loadingMore ? 'Loading...' : 'Load More'),
            ),
          ),
      ],
    );
  }

  Future<void> _openDetails(CrashReportRecord record) async {
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _CrashDetailsDialog(record: record, controller: _controller),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Crash Center',
            style: TextStyle(
                color: Color(0xff0f1b52),
                fontSize: 28,
                fontWeight: FontWeight.w900)),
        SizedBox(height: 5),
        Text(
          'Safe Flutter crash metadata for triage. Firebase Crashlytics remains the native-crash authority.',
          style:
              TextStyle(color: Color(0xff64748b), fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _Metrics extends StatelessWidget {
  final CrashCenterCounts counts;
  const _Metrics({required this.counts});

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        'Total reports',
        counts.total,
        Icons.analytics_outlined,
        const Color(0xff2563eb)
      ),
      (
        'Open',
        counts.open,
        Icons.error_outline_rounded,
        const Color(0xffdc2626)
      ),
      (
        'Fatal',
        counts.fatal,
        Icons.warning_amber_rounded,
        const Color(0xffb91c1c)
      ),
      (
        'Resolved',
        counts.resolved,
        Icons.task_alt_rounded,
        const Color(0xff16a34a)
      ),
      (
        'Last 24 hours',
        counts.last24Hours,
        Icons.schedule_rounded,
        const Color(0xff7c3aed)
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1050
          ? 5
          : (constraints.maxWidth >= 620 ? 3 : 2);
      final gap = 10.0;
      final cardWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final item in items)
            SizedBox(
              width: cardWidth,
              child: _MetricCard(
                  label: item.$1,
                  value: item.$2,
                  icon: item.$3,
                  color: item.$4),
            ),
        ],
      );
    });
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  const _MetricCard(
      {required this.label,
      required this.value,
      required this.icon,
      required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: .18)),
        ),
        child: Row(children: [
          CircleAvatar(
              backgroundColor: color.withValues(alpha: .1),
              child: Icon(icon, color: color)),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('$value',
                    style: const TextStyle(
                        fontSize: 21, fontWeight: FontWeight.w900)),
                Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xff64748b),
                        fontWeight: FontWeight.w700)),
              ])),
        ]),
      );
}

class _Toolbar extends StatelessWidget {
  final CrashCenterController controller;
  final TextEditingController searchController;
  const _Toolbar({required this.controller, required this.searchController});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xffe2e8f0))),
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
              child: TextField(
                controller: searchController,
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search loaded reports',
                    isDense: true,
                    border: OutlineInputBorder()),
              ),
            ),
            DropdownButton<CrashReportStatus?>(
              value: controller.filter.status,
              hint: const Text('All statuses'),
              items: [
                const DropdownMenuItem<CrashReportStatus?>(
                    value: null, child: Text('All statuses')),
                ...CrashReportStatus.values.map((status) =>
                    DropdownMenuItem(value: status, child: Text(status.name))),
              ],
              onChanged: controller.setStatus,
            ),
            FilterChip(
              label: const Text('Fatal only'),
              selected: controller.filter.fatal == true,
              onSelected: (selected) =>
                  controller.setFatal(selected ? true : null),
            ),
            IconButton(
                tooltip: 'Refresh',
                onPressed: controller.loadInitial,
                icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
      );
}

class _DesktopTable extends StatelessWidget {
  final List<CrashReportRecord> reports;
  final ValueChanged<CrashReportRecord> onOpen;
  const _DesktopTable({required this.reports, required this.onOpen});

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Severity')),
              DataColumn(label: Text('Error')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Device / app')),
              DataColumn(label: Text('Owner / screen')),
              DataColumn(label: Text('Received')),
            ],
            rows: reports.map((record) {
              final report = record.report;
              return DataRow(onSelectChanged: (_) => onOpen(record), cells: [
                DataCell(Icon(
                    report.fatal
                        ? Icons.dangerous_rounded
                        : Icons.warning_amber_rounded,
                    color: report.fatal
                        ? const Color(0xffb91c1c)
                        : const Color(0xffd97706))),
                DataCell(SizedBox(
                    width: 280,
                    child: Text('${report.errorType}\n${report.errorMessage}',
                        maxLines: 3, overflow: TextOverflow.ellipsis))),
                DataCell(CrashStatusBadge(status: report.status)),
                DataCell(Text(
                    '${report.deviceDisplayName}\n${report.appVersion} (${report.buildNumber})')),
                DataCell(Text(
                    '${_short(report.ownerUid)}\n${report.screenName.isEmpty ? report.moduleName : report.screenName}')),
                DataCell(Text(_date(report.receivedAt))),
              ]);
            }).toList(),
          ),
        ),
      );
}

class _CrashCard extends StatelessWidget {
  final CrashReportRecord record;
  final VoidCallback onTap;
  const _CrashCard({required this.record, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final report = record.report;
    return Card(
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(
                  report.fatal
                      ? Icons.dangerous_rounded
                      : Icons.warning_amber_rounded,
                  color: report.fatal
                      ? const Color(0xffb91c1c)
                      : const Color(0xffd97706)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(report.errorType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w900))),
              CrashStatusBadge(status: report.status),
            ]),
            const SizedBox(height: 9),
            Text(
                report.errorMessage.isEmpty
                    ? 'No safe message available.'
                    : report.errorMessage,
                maxLines: 3,
                overflow: TextOverflow.ellipsis),
            const Divider(height: 22),
            Wrap(spacing: 14, runSpacing: 7, children: [
              _meta(Icons.phone_android_rounded, report.deviceDisplayName),
              _meta(Icons.apps_rounded,
                  '${report.appVersion} (${report.buildNumber})'),
              _meta(Icons.person_outline_rounded, _short(report.ownerUid)),
              _meta(Icons.schedule_rounded, _date(report.receivedAt)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _CrashDetailsDialog extends StatefulWidget {
  final CrashReportRecord record;
  final CrashCenterController controller;
  const _CrashDetailsDialog({required this.record, required this.controller});

  @override
  State<_CrashDetailsDialog> createState() => _CrashDetailsDialogState();
}

class _CrashDetailsDialogState extends State<_CrashDetailsDialog> {
  late CrashReportStatus _status = widget.record.report.status;
  late final TextEditingController _note =
      TextEditingController(text: widget.record.report.adminNote);
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.record.report;
    final sourceLocation = CrashSourceLocationParser.parse(report.stackTrace);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 760),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 10, 10),
            child: Row(children: [
              Expanded(
                  child: Text(report.errorType,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 21, fontWeight: FontWeight.w900))),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      CrashStatusBadge(status: report.status),
                      Chip(
                          label: Text(report.fatal ? 'Fatal' : 'Non-fatal'),
                          avatar: Icon(
                              report.fatal
                                  ? Icons.dangerous_rounded
                                  : Icons.warning_amber_rounded,
                              size: 18)),
                      FutureBuilder<int>(
                        future: widget.controller
                            .fingerprintCount(report.fingerprint),
                        builder: (_, snapshot) => Chip(
                            label:
                                Text('${snapshot.data ?? '...'} occurrences')),
                      ),
                    ]),
                    const SizedBox(height: 14),
                    _section('Incident summary', [
                      _line('Safe message', report.errorMessage),
                      _line('Fingerprint', report.fingerprint),
                      _line('First/latest received', _date(report.receivedAt)),
                    ]),
                    _section('Device and app', [
                      _line('Phone', report.deviceDisplayName),
                      _line('Android',
                          '${report.androidVersion}${report.androidSdkInt == null ? '' : ' · SDK ${report.androidSdkInt}'}'),
                      _line('App',
                          '${report.appVersion} (${report.buildNumber})'),
                      _line('Platform / environment',
                          '${report.platform} · ${report.environment}'),
                      _line('Install ID', report.shortInstallId),
                    ]),
                    _section('Owner and operation', [
                      _line('Owner UID', report.ownerUid),
                      _line('Library ID', report.libraryId),
                      _line('Route / screen',
                          '${report.routeName} · ${report.screenName}'),
                      _line('Module / operation',
                          '${report.moduleName} · ${report.operationName}'),
                    ]),
                    _section(
                      'Source location',
                      sourceLocation == null
                          ? const [
                              Text(
                                'Source location not available from this stack trace.',
                              ),
                            ]
                          : [
                              _line('File', sourceLocation.file),
                              _line('Function', sourceLocation.function),
                              _line(
                                'Line / Column',
                                '${sourceLocation.line} : ${sourceLocation.column}',
                              ),
                            ],
                    ),
                    const Text('Sanitized stack trace',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: const Color(0xff0f172a),
                          borderRadius: BorderRadius.circular(12)),
                      child: SelectableText(
                          report.stackTrace.isEmpty
                              ? 'No stack trace available.'
                              : report.stackTrace,
                          style: const TextStyle(
                              color: Color(0xffe2e8f0),
                              fontFamily: 'monospace',
                              fontSize: 12)),
                    ),
                    const SizedBox(height: 18),
                    const Text('Resolution workflow',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<CrashReportStatus>(
                      initialValue: _status,
                      decoration: const InputDecoration(
                          labelText: 'Status', border: OutlineInputBorder()),
                      items: CrashReportStatus.values
                          .map((status) => DropdownMenuItem(
                              value: status, child: Text(status.name)))
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _status = value ?? _status),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                        controller: _note,
                        maxLength: 2000,
                        maxLines: 4,
                        decoration: const InputDecoration(
                            labelText: 'Internal Super Admin note',
                            border: OutlineInputBorder())),
                    if (report.resolvedBy.isNotEmpty)
                      _line('Resolved by / time',
                          '${report.resolvedBy} · ${_date(report.resolvedAt)}'),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: _saving
                            ? const SizedBox.square(
                                dimension: 17,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.save_outlined),
                        label: const Text('Save workflow'),
                      ),
                    ),
                  ]),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller
          .updateWorkflow(widget.record, _status, _note.text);
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
}

class _StateCard extends StatelessWidget {
  final Widget child;
  const _StateCard({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Card(
      elevation: 0,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 20),
          child: Center(child: child)));
}

Widget _section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        ...children,
      ]),
    );

Widget _line(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SelectableText('$label: ${value.trim().isEmpty ? '-' : value}'),
    );

Widget _meta(IconData icon, String value) =>
    Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: const Color(0xff64748b)),
      const SizedBox(width: 5),
      Text(value.trim().isEmpty ? '-' : value,
          style: const TextStyle(
              fontSize: 12,
              color: Color(0xff475569),
              fontWeight: FontWeight.w700)),
    ]);

String _short(String value) => value.length <= 12
    ? value
    : '${value.substring(0, 8)}...${value.substring(value.length - 4)}';

String _date(DateTime? value) {
  if (value == null) return '-';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}
