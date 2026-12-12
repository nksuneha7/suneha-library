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
import 'desk_qr_poster_pdf.dart';

class LibraryDeskQrScreen extends StatefulWidget {
  const LibraryDeskQrScreen({
    super.key,
    this.initialSettings,
    this.initialPosterInfo,
    this.loadSettingsFn,
    this.loadPosterInfoFn,
    this.saveSettingsFn,
  });

  final AttendanceSettingsModel? initialSettings;
  final LibraryPosterInfo? initialPosterInfo;
  final Future<AttendanceSettingsModel> Function()? loadSettingsFn;
  final Future<LibraryPosterInfo> Function()? loadPosterInfoFn;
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
  LibraryPosterInfo _posterInfo =
      const LibraryPosterInfo(libraryName: 'Suneha Library');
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
    if (widget.initialPosterInfo != null) {
      _posterInfo = widget.initialPosterInfo!;
    }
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
      final infoFuture = widget.loadPosterInfoFn != null
          ? widget.loadPosterInfoFn!()
          : AttendanceService.instance.currentOwnerUidOrNull != null
              ? LibraryBrandingService().loadPosterInfo().catchError(
                    (_) =>
                        const LibraryPosterInfo(libraryName: 'Suneha Library'),
                  )
              : Future<LibraryPosterInfo>.value(
                  const LibraryPosterInfo(libraryName: 'Suneha Library'),
                );

      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        settingsFuture,
        infoFuture,
      ]);
      if (!mounted) return;
      final loaded = results[0] as AttendanceSettingsModel;
      final posterInfo = results[1] as LibraryPosterInfo;
      setState(() {
        _posterInfo = posterInfo.libraryName.trim().isEmpty
            ? LibraryPosterInfo(
                libraryName: 'Suneha Library',
                libraryCode: posterInfo.libraryCode,
                address: posterInfo.address,
                phone: posterInfo.phone,
                timings: posterInfo.timings,
                logoBytes: posterInfo.logoBytes,
              )
            : posterInfo;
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
    final brandCrest = await LibraryBrandingService.loadBrandCrestBytes();
    return DeskQrPosterPdfBuilder.buildBytes(
      settings: settings,
      info: _posterInfo,
      brandLogoBytes: brandCrest,
    );
  }

  void _openPosterPreview() {
    final settings = _settings;
    if (settings == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: _pageBg,
          appBar: AppBar(
            title: const Text(
              'A4 QR Poster Preview',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            foregroundColor: Colors.white,
            elevation: 0,
            flexibleSpace: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [_royalIndigo, _vividViolet, _royalBlue],
                ),
              ),
            ),
          ),
          body: PdfPreview(
            build: (_) => _buildPosterPdfBytes(settings),
            initialPageFormat: PdfPageFormat.a4,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            pdfFileName: 'library_attendance_qr_v${settings.qrVersion}.pdf',
          ),
        ),
      ),
    );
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

  static const Color _royalIndigo = Color(0xff4c1d95);
  static const Color _primaryViolet = Color(0xff6d28d9);
  static const Color _vividViolet = Color(0xff7c3aed);
  static const Color _royalBlue = Color(0xff2563eb);
  static const Color _pageBg = Color(0xfff8f5ff);
  static const Color _softSurface = Color(0xfff5f3ff);
  static const Color _softBorder = Color(0xffddd6fe);
  static const Color _inkPrimary = Color(0xff0f172a);
  static const Color _inkSecondary = Color(0xff475569);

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
      backgroundColor: _pageBg,
      appBar: AppBar(
        title: const Text(
          'Library Desk QR & Settings',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [_royalIndigo, _vividViolet, _royalBlue],
            ),
          ),
        ),
        actions: [
          if (!_isLoading && widget.initialSettings == null)
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadData,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: _softBorder),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            size: 40,
                            color: _primaryViolet,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: _loadData,
                            style: FilledButton.styleFrom(
                              backgroundColor: _primaryViolet,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    if (isReadOnly)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xfffffbeb),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xfffde68a)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                              color: Color(0xff92400e),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Subscription expired — Viewing Desk QR in read-only mode.',
                                style: TextStyle(
                                  color: Color(0xff92400e),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    _buildQrCard(isReadOnly: isReadOnly),
                    const SizedBox(height: 16),
                    _buildSettingsCard(isReadOnly: isReadOnly),
                  ],
                ),
    );
  }

  Widget _buildPosterAvatar() {
    final logoBytes = _posterInfo.logoBytes;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xffc4b5fd), width: 1.4),
      ),
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      child: logoBytes != null && logoBytes.isNotEmpty
          ? Image.memory(
              logoBytes,
              width: 46,
              height: 46,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _buildInitialsText(),
            )
          : _buildInitialsText(),
    );
  }

  Widget _buildInitialsText() {
    return Text(
      _posterInfo.initials,
      style: const TextStyle(
        color: _royalIndigo,
        fontWeight: FontWeight.w900,
        fontSize: 16,
      ),
    );
  }

  Widget _buildQrCard({required bool isReadOnly}) {
    final settings = _settings!;
    final hasContactInfo = _posterInfo.address.isNotEmpty ||
        _posterInfo.phone.isNotEmpty ||
        _posterInfo.timings.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _softBorder, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x146d28d9),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_royalIndigo, _primaryViolet, _royalBlue],
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildPosterAvatar(),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Text(
                              'OFFICIAL DESK QR',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          if (_posterInfo.libraryCode.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _royalBlue,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                'ID: ${_posterInfo.libraryCode}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _posterInfo.libraryName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'QR v${settings.qrVersion}',
                    style: const TextStyle(
                      color: _primaryViolet,
                      fontWeight: FontWeight.w900,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              children: [
                if (hasContactInfo) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _softSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _softBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_posterInfo.address.isNotEmpty)
                          _infoLine(
                            Icons.location_on_outlined,
                            _posterInfo.address,
                          ),
                        if (_posterInfo.phone.isNotEmpty) ...[
                          if (_posterInfo.address.isNotEmpty)
                            const SizedBox(height: 5),
                          _infoLine(
                            Icons.phone_outlined,
                            'Helpline: ${_posterInfo.phone}',
                          ),
                        ],
                        if (_posterInfo.timings.isNotEmpty) ...[
                          if (_posterInfo.address.isNotEmpty ||
                              _posterInfo.phone.isNotEmpty)
                            const SizedBox(height: 5),
                          _infoLine(
                            Icons.schedule_outlined,
                            'Hours: ${_posterInfo.timings}',
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  decoration: BoxDecoration(
                    color: _pageBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _softBorder),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: _softBorder),
                        ),
                        child: const Text(
                          'SCAN USING SUNEHA STUDENT APP',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: _primaryViolet,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: 204,
                        height: 204,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _vividViolet,
                            width: 1.8,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x146d28d9),
                              blurRadius: 14,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: _qrPngBytes != null
                            ? Image.memory(_qrPngBytes!, fit: BoxFit.contain)
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.qr_code_2_rounded,
                                    size: 72,
                                    color: _primaryViolet,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'QR v${settings.qrVersion} Ready',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: _inkPrimary,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          _scanPill(
                            label: '1st Scan: Entry',
                            bg: const Color(0xffdcfce7),
                            border: const Color(0xff86efac),
                            fg: const Color(0xff166534),
                          ),
                          _scanPill(
                            label: '2nd Scan: Exit',
                            bg: const Color(0xffdbeafe),
                            border: const Color(0xff93c5fd),
                            fg: const Color(0xff1d4ed8),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _softSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _softBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Included in A4 PDF Poster',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: _royalIndigo,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _miniTag('1. Open App'),
                          _miniTag('2. Tap Scan QR'),
                          _miniTag('3. Scan Library QR'),
                          _miniTag('4. Confirm'),
                          _miniTag(settings.qrMode.label),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () => _printOrShare(share: true),
                    icon: const Icon(Icons.download_rounded, size: 20),
                    label: const Text(
                      'Download / Share PDF',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryViolet,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (_, constraints) {
                    final previewBtn = OutlinedButton.icon(
                      onPressed: _openPosterPreview,
                      icon: const Icon(Icons.visibility_rounded, size: 18),
                      label: const Text(
                        'Preview PDF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _royalBlue,
                        side: const BorderSide(color: _softBorder, width: 1.3),
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    );
                    final printBtn = OutlinedButton.icon(
                      onPressed: () => _printOrShare(share: false),
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text(
                        'Print Poster',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _primaryViolet,
                        side: const BorderSide(color: _softBorder, width: 1.3),
                        backgroundColor: _pageBg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    );
                    if (constraints.maxWidth < 260) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          previewBtn,
                          const SizedBox(height: 8),
                          printBtn,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: previewBtn),
                        const SizedBox(width: 10),
                        Expanded(child: printBtn),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(
                          ClipboardData(text: settings.buildDeskQrPayload()),
                        );
                        if (!mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(content: Text('QR payload copied')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copy Link'),
                    ),
                    if (!isReadOnly)
                      TextButton.icon(
                        onPressed: _isSaving ? null : _confirmRegenerate,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Regenerate New QR Secret'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xffdc2626),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoLine(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 15, color: _primaryViolet),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: _inkSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _scanPill({
    required String label,
    required Color bg,
    required Color border,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }

  Widget _miniTag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _softBorder),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: _royalIndigo,
        ),
      ),
    );
  }

  InputDecoration _themedFieldDecoration({
    required String labelText,
    String? helperText,
  }) {
    return InputDecoration(
      labelText: labelText,
      helperText: helperText,
      filled: true,
      fillColor: _pageBg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _softBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _softBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _primaryViolet, width: 1.6),
      ),
    );
  }

  Widget _buildSettingsCard({required bool isReadOnly}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _softBorder, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x106d28d9),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _softSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _softBorder),
                ),
                child: const Icon(
                  Icons.tune_rounded,
                  size: 19,
                  color: _primaryViolet,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Student App & Check-In Rules',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: _inkPrimary,
                      ),
                    ),
                    Text(
                      'Configure scan verification, GPS radius & device lock',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<AttendanceQrMode>(
            key: ValueKey<AttendanceQrMode>(_selectedMode),
            initialValue: _selectedMode,
            isExpanded: true,
            decoration: _themedFieldDecoration(labelText: 'QR Security Mode'),
            items: AttendanceQrMode.values
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(
                      m.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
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
            decoration: _themedFieldDecoration(
              labelText: 'Min Check-Out Gap (minutes)',
              helperText:
                  'Prevents accidental check-out if student scans twice quickly',
            ),
          ),
          if (_selectedMode == AttendanceQrMode.printedGps) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _radiusController,
              enabled: !isReadOnly,
              keyboardType: TextInputType.number,
              decoration: _themedFieldDecoration(
                labelText: 'Allowed GPS Radius (meters)',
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
                    decoration: _themedFieldDecoration(
                      labelText: 'Library Latitude',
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
                    decoration: _themedFieldDecoration(
                      labelText: 'Library Longitude',
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: _pageBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _softBorder),
            ),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  value: _allowMultipleSessions,
                  onChanged: isReadOnly
                      ? null
                      : (v) => setState(() => _allowMultipleSessions = v),
                  title: const Text(
                    'Allow Multiple In/Out Breaks Per Day',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: const Text(
                    'Lets students scan out for breaks and check back in later',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                const Divider(height: 1, color: _softBorder),
                SwitchListTile.adaptive(
                  key: const ValueKey('toggle-single-device-lock'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  value: _requireSingleDeviceLock,
                  onChanged: isReadOnly
                      ? null
                      : (v) => setState(() => _requireSingleDeviceLock = v),
                  title: const Text(
                    'Single-Phone Device Lock (Anti-Proxy)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: const Text(
                    'Restricts Desk QR attendance to each student\'s primary phone. Reset anytime from Student Profile.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: (isReadOnly || _isSaving)
                  ? null
                  : () => _saveSettings(regenerateSecret: false),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryViolet,
                foregroundColor: Colors.white,
                elevation: 0,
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
