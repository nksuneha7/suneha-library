import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../models/attendance_models.dart';
import '../../services/attendance_service.dart';
import '../../services/friendly_error_message.dart';
import '../../services/library_branding_service.dart';
import '../subscription_access_gate.dart';

class LibraryDeskQrScreen extends StatefulWidget {
  const LibraryDeskQrScreen({
    super.key,
    this.initialSettings,
    this.loadSettingsFn,
    this.saveSettingsFn,
  });

  final AttendanceSettingsModel? initialSettings;
  final Future<AttendanceSettingsModel> Function()? loadSettingsFn;
  final Future<AttendanceSettingsModel> Function(
    AttendanceSettingsModel settings, {
    bool regenerateSecret,
  })? saveSettingsFn;

  @override
  State<LibraryDeskQrScreen> createState() => _LibraryDeskQrScreenState();
}

class _LibraryDeskQrScreenState extends State<LibraryDeskQrScreen> {
  final TextEditingController _radiusController = TextEditingController();
  final TextEditingController _gapController = TextEditingController();
  final TextEditingController _latController = TextEditingController();
  final TextEditingController _lngController = TextEditingController();

  AttendanceSettingsModel? _settings;
  String _libraryName = 'Suneha Library';
  Uint8List? _qrPngBytes;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _allowMultipleSessions = true;
  bool _requireSingleDeviceLock = true;
  AttendanceQrMode _selectedMode = AttendanceQrMode.printedSimple;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialSettings != null) {
      _applySettings(widget.initialSettings!);
      _isLoading = false;
      _renderQrPreview();
    } else {
      _loadData();
    }
  }

  @override
  void dispose() {
    _radiusController.dispose();
    _gapController.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  void _applySettings(AttendanceSettingsModel s) {
    _settings = s;
    _selectedMode = s.qrMode;
    _allowMultipleSessions = s.allowMultipleSessionsPerDay;
    _requireSingleDeviceLock = s.requireSingleDeviceLock;
    _radiusController.text = s.allowedRadiusMeters.toString();
    _gapController.text = s.minCheckoutGapMinutes.toString();
    _latController.text = s.libraryLat?.toStringAsFixed(6) ?? '';
    _lngController.text = s.libraryLng?.toStringAsFixed(6) ?? '';
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final settingsFuture = widget.loadSettingsFn != null
          ? widget.loadSettingsFn!()
          : AttendanceService.instance.loadOrCreateSettings();
      final nameFuture =
          AttendanceService.instance.currentOwnerUidOrNull != null
              ? LibraryBrandingService()
                  .loadCurrentLibraryName()
                  .catchError((_) => 'Suneha Library')
              : Future<String>.value('Suneha Library');

      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        settingsFuture,
        nameFuture,
      ]);
      if (!mounted) return;
      final loaded = results[0] as AttendanceSettingsModel;
      final name = (results[1] as String).trim();
      setState(() {
        _libraryName = name.isEmpty ? 'Suneha Library' : name;
        _applySettings(loaded);
        _isLoading = false;
      });
      await _renderQrPreview();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'Unable to load Library Desk QR settings.',
        );
      });
    }
  }

  Future<Uint8List> _buildPosterPdfBytes(
    AttendanceSettingsModel settings,
  ) async {
    final doc = pw.Document();
    final payload = settings.buildDeskQrPayload();

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) {
          return pw.Container(
            padding: const pw.EdgeInsets.all(28),
            decoration: pw.BoxDecoration(
              borderRadius: pw.BorderRadius.circular(18),
              border: pw.Border.all(
                color: const PdfColor.fromInt(0xff7c3aed),
                width: 2.5,
              ),
            ),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Text(
                  _libraryName.toUpperCase(),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor.fromInt(0xff4c1d95),
                  ),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  'SCAN FOR LIBRARY ATTENDANCE (CHECK-IN / CHECK-OUT)',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(
                    fontSize: 12,
                    color: PdfColor.fromInt(0xff475569),
                  ),
                ),
                pw.SizedBox(height: 24),
                pw.Container(
                  padding: const pw.EdgeInsets.all(18),
                  decoration: pw.BoxDecoration(
                    borderRadius: pw.BorderRadius.circular(16),
                    border: pw.Border.all(
                      color: const PdfColor.fromInt(0xffe2e8f0),
                      width: 1.5,
                    ),
                  ),
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: payload,
                    width: 220,
                    height: 220,
                  ),
                ),
                pw.SizedBox(height: 20),
                pw.Text(
                  '1st Scan = Entry Check-In  |  2nd Scan = Exit Check-Out',
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor.fromInt(0xff0f172a),
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Desk QR Version v${settings.qrVersion} | Mode: ${settings.qrMode.label}',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColor.fromInt(0xff64748b),
                  ),
                ),
                pw.SizedBox(height: 20),
                pw.Text(
                  LibraryBrandingService.poweredByFooter,
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColor.fromInt(0xff94a3b8),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return doc.save();
  }

  Future<void> _renderQrPreview() async {
    final settings = _settings;
    if (settings == null) return;
    try {
      final qrDoc = pw.Document();
      qrDoc.addPage(
        pw.Page(
          pageFormat: const PdfPageFormat(260, 260, marginAll: 12),
          build: (_) => pw.Center(
            child: pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: settings.buildDeskQrPayload(),
              width: 220,
              height: 220,
            ),
          ),
        ),
      );
      final bytes = await qrDoc.save();
      await for (final raster in Printing.raster(bytes, dpi: 150)) {
        final png = await raster.toPng();
        if (!mounted) return;
        setState(() => _qrPngBytes = png);
        break;
      }
    } catch (_) {
      // Safe fallback in headless tests / environments without native PDF rasterizer
    }
  }

  Future<void> _saveSettings({bool regenerateSecret = false}) async {
    final settings = _settings;
    if (settings == null || _isSaving) return;

    final parsedRadius = int.tryParse(_radiusController.text.trim()) ?? 100;
    final parsedGap = int.tryParse(_gapController.text.trim()) ?? 10;
    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());

    if (_selectedMode == AttendanceQrMode.printedGps &&
        (lat == null || lng == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter Library Latitude and Longitude for GPS Location mode.',
          ),
        ),
      );
      return;
    }

    final updated = settings.copyWith(
      qrMode: _selectedMode,
      allowedRadiusMeters: parsedRadius.clamp(20, 1000),
      minCheckoutGapMinutes: parsedGap.clamp(0, 180),
      allowMultipleSessionsPerDay: _allowMultipleSessions,
      requireSingleDeviceLock: _requireSingleDeviceLock,
      libraryLat: lat,
      libraryLng: lng,
      clearLocation: lat == null || lng == null,
    );

    setState(() => _isSaving = true);
    try {
      final saved = await (widget.saveSettingsFn != null
          ? widget.saveSettingsFn!(updated, regenerateSecret: regenerateSecret)
          : AttendanceService.instance.saveSettings(
              updated,
              regenerateSecret: regenerateSecret,
            ));
      if (!mounted) return;
      setState(() {
        _applySettings(saved);
        _isSaving = false;
      });
      await _renderQrPreview();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            regenerateSecret
                ? 'New Desk QR generated (v${saved.qrVersion}). Old QR codes are invalidated.'
                : 'Attendance & QR settings saved.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Could not save settings.'),
          ),
        ),
      );
    }
  }

  Future<void> _confirmRegenerate() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Regenerate Library Desk QR?'),
        content: const Text(
          'Old printed QR codes will stop working once you generate a new version. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xff7c3aed),
              foregroundColor: Colors.white,
            ),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await _saveSettings(regenerateSecret: true);
    }
  }

  Future<void> _printOrShare({required bool share}) async {
    final settings = _settings;
    if (settings == null) return;
    try {
      final bytes = await _buildPosterPdfBytes(settings);
      if (!mounted) return;
      if (share) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'library_attendance_qr_v${settings.qrVersion}.pdf',
        );
      } else {
        await Printing.layoutPdf(onLayout: (_) async => bytes);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Could not prepare QR PDF.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReadOnly = context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access
            .isReadOnly ??
        false;

    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: const Text(
          'Library Desk QR & Settings',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xff4c1d95), Color(0xff7c3aed)],
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _loadData,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (isReadOnly)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xfffffbeb),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xfffde68a)),
                        ),
                        child: const Text(
                          'Subscription expired — Viewing Desk QR in read-only mode.',
                          style: TextStyle(
                            color: Color(0xff92400e),
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    _buildQrCard(isReadOnly: isReadOnly),
                    const SizedBox(height: 14),
                    _buildSettingsCard(isReadOnly: isReadOnly),
                  ],
                ),
    );
  }

  Widget _buildQrCard({required bool isReadOnly}) {
    final settings = _settings!;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _libraryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: Color(0xff0f172a),
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xfff3e8ff),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'QR v${settings.qrVersion}',
                  style: const TextStyle(
                    color: Color(0xff7c3aed),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Print and place this QR on the library desk. Students scan from Student App: 1st Scan = Check-In, 2nd Scan = Check-Out.',
            style: TextStyle(
              color: Color(0xff64748b),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: 210,
            height: 210,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xffcbd5e1), width: 1.4),
            ),
            child: _qrPngBytes != null
                ? Image.memory(_qrPngBytes!, fit: BoxFit.contain)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.qr_code_2_rounded,
                        size: 72,
                        color: Color(0xff7c3aed),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'QR v${settings.qrVersion} Ready',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xff334155),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: () => _printOrShare(share: false),
                icon: const Icon(Icons.print_rounded, size: 18),
                label: const Text('Print Poster'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xff7c3aed),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _printOrShare(share: true),
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Share PDF'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xff7c3aed),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: settings.buildDeskQrPayload()),
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('QR payload copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: const Text('Copy Link'),
              ),
            ],
          ),
          if (!isReadOnly) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _isSaving ? null : _confirmRegenerate,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Regenerate New QR Secret'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xffdc2626),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettingsCard({required bool isReadOnly}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xffe2e8f0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Student App & Check-In Rules',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: Color(0xff0f172a),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<AttendanceQrMode>(
            key: ValueKey<AttendanceQrMode>(_selectedMode),
            initialValue: _selectedMode,
            decoration: InputDecoration(
              labelText: 'QR Security Mode',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            items: AttendanceQrMode.values
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(m.label),
                  ),
                )
                .toList(growable: false),
            onChanged: isReadOnly
                ? null
                : (v) {
                    if (v != null) setState(() => _selectedMode = v);
                  },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _gapController,
            enabled: !isReadOnly,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Min Check-Out Gap (minutes)',
              helperText:
                  'Prevents accidental check-out if student scans twice quickly',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (_selectedMode == AttendanceQrMode.printedGps) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _radiusController,
              enabled: !isReadOnly,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Allowed GPS Radius (meters)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _latController,
                    enabled: !isReadOnly,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Library Latitude',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _lngController,
                    enabled: !isReadOnly,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Library Longitude',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _allowMultipleSessions,
            onChanged: isReadOnly
                ? null
                : (v) => setState(() => _allowMultipleSessions = v),
            title: const Text(
              'Allow Multiple In/Out Breaks Per Day',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
            subtitle: const Text(
              'Lets students scan out for breaks and check back in later',
              style: TextStyle(fontSize: 12),
            ),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('toggle-single-device-lock'),
            contentPadding: EdgeInsets.zero,
            value: _requireSingleDeviceLock,
            onChanged: isReadOnly
                ? null
                : (v) => setState(() => _requireSingleDeviceLock = v),
            title: const Text(
              'Single-Phone Device Lock (Anti-Proxy)',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
            subtitle: const Text(
              'Restricts Desk QR attendance to each student\'s primary phone. Reset anytime from Student Profile.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: (isReadOnly || _isSaving)
                  ? null
                  : () => _saveSettings(regenerateSecret: false),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xff7c3aed),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                _isSaving ? 'Saving...' : 'Save Settings',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
