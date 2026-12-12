import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/attendance_models.dart';
import '../../services/library_branding_service.dart';

/// Builds a print-ready, single-page A4 Desk QR attendance poster PDF using
/// exclusively the library owner's configured details and branding.
abstract final class DeskQrPosterPdfBuilder {
  static const PdfColor _navyDark = PdfColor.fromInt(0xff1e1b4b);
  static const PdfColor _royalIndigo = PdfColor.fromInt(0xff312e81);
  static const PdfColor _primaryViolet = PdfColor.fromInt(0xff6d28d9);
  static const PdfColor _royalBlue = PdfColor.fromInt(0xff2563eb);
  static const PdfColor _stepBlue = PdfColor.fromInt(0xff1e40af);
  static const PdfColor _gold = PdfColor.fromInt(0xfff59e0b);
  static const PdfColor _goldLight = PdfColor.fromInt(0xfffbbf24);
  static const PdfColor _amberSoft = PdfColor.fromInt(0xfffde68a);
  static const PdfColor _softCanvas = PdfColor.fromInt(0xfff8faff);
  static const PdfColor _softTint = PdfColor.fromInt(0xfff5f3ff);
  static const PdfColor _softBorder = PdfColor.fromInt(0xffddd6fe);
  static const PdfColor _slateBorder = PdfColor.fromInt(0xffcbd5e1);
  static const PdfColor _inkPrimary = PdfColor.fromInt(0xff0f172a);
  static const PdfColor _inkSecondary = PdfColor.fromInt(0xff475569);
  static const PdfColor _inkMuted = PdfColor.fromInt(0xff64748b);

  static const String _topWaveSvg = '''
<svg viewBox="0 0 660 28" xmlns="http://www.w3.org/2000/svg">
  <path d="M0,0 L660,0 L660,12 Q495,28 330,13 Q165,-2 0,14 Z" fill="#1e1b4b"/>
  <path d="M0,14 Q165,-2 330,13 Q495,28 660,12 L660,17 Q495,31 330,17 Q165,3 0,18 Z" fill="#f59e0b"/>
</svg>
''';

  static const String _bottomWaveSvg = '''
<svg viewBox="0 0 660 24" xmlns="http://www.w3.org/2000/svg">
  <path d="M0,8 Q165,22 330,8 Q495,-4 660,10 L660,15 Q495,1 330,13 Q165,27 0,13 Z" fill="#f59e0b"/>
  <path d="M0,13 Q165,27 330,13 Q495,1 660,15 L660,24 L0,24 Z" fill="#1e1b4b"/>
</svg>
''';

  static const String _sunehaCrestSvg = '''
<svg viewBox="0 0 64 56" xmlns="http://www.w3.org/2000/svg">
  <path d="M6,34 Q20,27 32,38 Q44,27 58,34 L56,48 Q44,41 32,51 Q20,41 8,48 Z" fill="#4c1d95"/>
  <path d="M9,29 Q21,23 32,33 Q43,23 55,29 L54,36 Q43,30 32,40 Q21,30 10,36 Z" fill="#6d28d9"/>
  <rect x="20" y="18" width="5" height="12" fill="#fbbf24"/>
  <rect x="28" y="13" width="5" height="17" fill="#f59e0b"/>
  <rect x="36" y="8" width="5" height="22" fill="#f59e0b"/>
  <path d="M31,35 Q39,20 49,9 L44,8 L54,4 L53,15 L49,11 Q41,22 33,36 Z" fill="#fbbf24"/>
</svg>
''';

  static const String _scannerReticleSvg = '''
<svg viewBox="0 0 44 44" xmlns="http://www.w3.org/2000/svg">
  <path d="M5,14 L5,5 L14,5 M30,5 L39,5 L39,14 M39,30 L39,39 L30,39 M14,39 L5,39 L5,30" fill="none" stroke="#2563eb" stroke-width="3.2" stroke-linecap="round"/>
  <circle cx="22" cy="22" r="6" fill="none" stroke="#4c1d95" stroke-width="2.5"/>
</svg>
''';

  static const String _scanArrowSvg = '''
<svg viewBox="0 0 68 28" xmlns="http://www.w3.org/2000/svg">
  <path d="M60,5 Q40,22 12,19" fill="none" stroke="#1e1b4b" stroke-width="3.2" stroke-linecap="round"/>
  <path d="M19,12 L8,19 L19,24" fill="none" stroke="#1e1b4b" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
''';

  static const String _stepScanBtnSvg = '''
<svg viewBox="0 0 36 36" xmlns="http://www.w3.org/2000/svg">
  <path d="M5,12 L5,5 L12,5 M24,5 L31,5 L31,12 M31,24 L31,31 L24,31 M12,31 L5,31 L5,24" fill="none" stroke="#1e1b4b" stroke-width="2.6" stroke-linecap="round"/>
  <line x1="10" y1="18" x2="26" y2="18" stroke="#2563eb" stroke-width="2.6" stroke-linecap="round"/>
</svg>
''';

  static const String _stepMiniQrSvg = '''
<svg viewBox="0 0 36 36" xmlns="http://www.w3.org/2000/svg">
  <path d="M5,12 L5,5 L12,5 M24,5 L31,5 L31,12 M31,24 L31,31 L24,31 M12,31 L5,31 L5,24" fill="none" stroke="#1e1b4b" stroke-width="2.2" stroke-linecap="round"/>
  <rect x="10" y="10" width="6" height="6" fill="#1e1b4b"/>
  <rect x="20" y="10" width="6" height="6" fill="#1e1b4b"/>
  <rect x="10" y="20" width="6" height="6" fill="#1e1b4b"/>
  <rect x="20" y="20" width="6" height="6" fill="#6d28d9"/>
</svg>
''';

  static const String _stepCheckSvg = '''
<svg viewBox="0 0 36 36" xmlns="http://www.w3.org/2000/svg">
  <circle cx="18" cy="18" r="15" fill="#16a34a"/>
  <path d="M11,18.5 L16,23.5 L26,13.5" fill="none" stroke="#ffffff" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
''';

  static const String _locationPinSvg = '''
<svg viewBox="0 0 28 36" xmlns="http://www.w3.org/2000/svg">
  <path d="M14,2 C7.4,2 2,7.4 2,14 C2,23 14,34 14,34 C14,34 26,23 26,14 C26,7.4 20.6,2 14,2 Z" fill="#ffffff"/>
  <circle cx="14" cy="14" r="5" fill="#1e1b4b"/>
</svg>
''';

  static const String _shieldCheckSvg = '''
<svg viewBox="0 0 36 36" xmlns="http://www.w3.org/2000/svg">
  <path d="M18,3 L31,8 L31,17 C31,25 25,30 18,33 C11,30 5,25 5,17 L5,8 Z" fill="#fbbf24"/>
  <path d="M12,18 L16.5,22.5 L25,14" fill="none" stroke="#1e1b4b" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
''';

  /// Generates printable single-page A4 PDF bytes for [settings] and [info].
  static Future<Uint8List> buildBytes({
    required AttendanceSettingsModel settings,
    required LibraryPosterInfo info,
    Uint8List? brandLogoBytes,
  }) async {
    final doc = pw.Document();
    final payload = settings.buildDeskQrPayload();

    final libraryTitle = _pdfSafe(
      info.libraryName.trim().isEmpty ? 'Suneha Library' : info.libraryName,
    );
    final code = _pdfSafe(info.libraryCode);
    final address = _pdfSafe(info.address);
    final phone = _pdfSafe(info.phone);
    final timings = _pdfSafe(info.timings);

    pw.ImageProvider? ownerLogo = _tryDecodeImage(info.logoBytes);
    pw.ImageProvider? brandCrest = _tryDecodeImage(brandLogoBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(14),
        build: (_) => pw.Container(
          decoration: pw.BoxDecoration(
            color: PdfColors.white,
            borderRadius: pw.BorderRadius.circular(14),
            border: pw.Border.all(color: _royalIndigo, width: 1.4),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.SvgImage(
                svg: _topWaveSvg,
                width: PdfPageFormat.a4.width - 30,
                height: 24,
                fit: pw.BoxFit.fill,
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    _buildBrandLockup(
                      ownerLogo: ownerLogo,
                      brandCrest: brandCrest,
                    ),
                    pw.SizedBox(height: 8),
                    _buildLibraryBanners(
                      libraryTitle: libraryTitle,
                      libraryCode: code,
                    ),
                    pw.SizedBox(height: 11),
                    _buildHeroQrSection(
                      payload: payload,
                      settings: settings,
                      brandCrest: brandCrest,
                    ),
                    pw.SizedBox(height: 10),
                    _buildStepsSection(
                      libraryCode: code,
                      settings: settings,
                      brandCrest: brandCrest,
                    ),
                    pw.SizedBox(height: 10),
                    _buildLocationFooterBanner(
                      libraryTitle: libraryTitle,
                      libraryCode: code,
                      address: address,
                      phone: phone,
                      timings: timings,
                      settings: settings,
                    ),
                    pw.SizedBox(height: 8),
                    _buildClosingSlogan(settings: settings),
                  ],
                ),
              ),
              pw.SvgImage(
                svg: _bottomWaveSvg,
                width: PdfPageFormat.a4.width - 30,
                height: 22,
                fit: pw.BoxFit.fill,
              ),
            ],
          ),
        ),
      ),
    );

    return doc.save();
  }

  static pw.ImageProvider? _tryDecodeImage(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  static pw.Widget _buildCrest({
    required pw.ImageProvider? image,
    required double size,
  }) {
    if (image != null) {
      return pw.ClipRRect(
        horizontalRadius: 8,
        verticalRadius: 8,
        child: pw.Image(
          image,
          width: size,
          height: size,
          fit: pw.BoxFit.contain,
        ),
      );
    }
    return pw.SvgImage(
      svg: _sunehaCrestSvg,
      width: size,
      height: size * 0.88,
    );
  }

  static pw.Widget _buildBrandLockup({
    required pw.ImageProvider? ownerLogo,
    required pw.ImageProvider? brandCrest,
  }) {
    final headerImage = ownerLogo ?? brandCrest;
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        _buildCrest(image: headerImage, size: 42),
        pw.SizedBox(width: 12),
        pw.Container(
          width: 1.5,
          height: 36,
          color: _slateBorder,
        ),
        pw.SizedBox(width: 12),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'Suneha Library',
              style: pw.TextStyle(
                fontSize: 21,
                fontWeight: pw.FontWeight.bold,
                color: _navyDark,
              ),
            ),
            pw.SizedBox(height: 1),
            pw.Text(
              'Knowledge  |  Learning  |  Success',
              style: pw.TextStyle(
                fontSize: 9.2,
                font: pw.Font.helveticaBoldOblique(),
                color: _inkSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildLibraryBanners({
    required String libraryTitle,
    required String libraryCode,
  }) {
    return pw.Column(
      children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: pw.BoxDecoration(
            color: _navyDark,
            borderRadius: pw.BorderRadius.circular(999),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Flexible(
                child: pw.Text(
                  libraryTitle,
                  maxLines: 2,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 15.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
              ),
              if (libraryCode.isNotEmpty) ...[
                pw.SizedBox(width: 10),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: pw.BoxDecoration(
                    color: _gold,
                    borderRadius: pw.BorderRadius.circular(999),
                  ),
                  child: pw.Text(
                    'ID: $libraryCode',
                    style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                      color: _navyDark,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        pw.SizedBox(height: 7),
        pw.Row(
          children: [
            pw.Expanded(
              child: pw.Container(height: 1.4, color: _slateBorder),
            ),
            pw.SizedBox(width: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 22,
                vertical: 4.5,
              ),
              decoration: pw.BoxDecoration(
                color: _goldLight,
                borderRadius: pw.BorderRadius.circular(999),
                border: pw.Border.all(color: _gold, width: 0.8),
              ),
              child: pw.Text(
                'STUDENT ATTENDANCE',
                style: pw.TextStyle(
                  fontSize: 11.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _navyDark,
                ),
              ),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Container(height: 1.4, color: _slateBorder),
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildHeroQrSection({
    required String payload,
    required AttendanceSettingsModel settings,
    required pw.ImageProvider? brandCrest,
  }) {
    final modeTag = settings.qrMode == AttendanceQrMode.printedGps
        ? 'GPS ${settings.allowedRadiusMeters}m | v${settings.qrVersion}'
        : 'Desk QR | v${settings.qrVersion}';

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        // Left: Crisp Vector Smartphone Mockup
        pw.Expanded(
          flex: 24,
          child: pw.Center(
            child: pw.Container(
              width: 106,
              padding: const pw.EdgeInsets.fromLTRB(7, 7, 7, 9),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(14),
                border: pw.Border.all(color: _inkPrimary, width: 2.2),
              ),
              child: pw.Column(
                children: [
                  pw.Container(
                    width: 28,
                    height: 3.5,
                    decoration: pw.BoxDecoration(
                      color: _inkPrimary,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                  ),
                  pw.SizedBox(height: 7),
                  _buildCrest(image: brandCrest, size: 22),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Suneha\nStudent',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                      color: _navyDark,
                    ),
                  ),
                  pw.SizedBox(height: 7),
                  pw.SvgImage(
                    svg: _scannerReticleSvg,
                    width: 34,
                    height: 34,
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    'Scan QR',
                    style: pw.TextStyle(
                      fontSize: 8.8,
                      fontWeight: pw.FontWeight.bold,
                      color: _inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Center: Extra-Large Framed Attendance QR
        pw.Expanded(
          flex: 50,
          child: pw.Center(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(16),
                border: pw.Border.all(color: _navyDark, width: 2.6),
              ),
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: payload,
                width: 188,
                height: 188,
              ),
            ),
          ),
        ),

        // Right: Scan Here Arrow + Use Suneha Student App
        pw.Expanded(
          flex: 26,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'Scan\nHere',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: _navyDark,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.SvgImage(
                svg: _scanArrowSvg,
                width: 56,
                height: 22,
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 7,
                ),
                decoration: pw.BoxDecoration(
                  color: _navyDark,
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'Use',
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                    pw.Text(
                      'Suneha',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _goldLight,
                      ),
                    ),
                    pw.Text(
                      'Student App',
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 3,
                ),
                decoration: pw.BoxDecoration(
                  color: _softTint,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: _softBorder, width: 0.8),
                ),
                child: pw.Text(
                  modeTag,
                  style: pw.TextStyle(
                    fontSize: 7.8,
                    fontWeight: pw.FontWeight.bold,
                    color: _primaryViolet,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildStepsSection({
    required String libraryCode,
    required AttendanceSettingsModel settings,
    required pw.ImageProvider? brandCrest,
  }) {
    final step1Sub =
        libraryCode.isEmpty ? 'Login & verify seat' : 'Link ID: $libraryCode';
    final step3Sub = settings.minCheckoutGapMinutes > 0
        ? '1st In | 2nd Out (${settings.minCheckoutGapMinutes}m)'
        : '1st In | 2nd Out';
    final step4Sub = settings.requireSingleDeviceLock
        ? 'Primary phone verified'
        : 'Daily log saved';

    return pw.Column(
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.Container(width: 14, height: 1.5, color: _gold),
            pw.SizedBox(width: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 5,
              ),
              decoration: pw.BoxDecoration(
                color: _navyDark,
                borderRadius: pw.BorderRadius.circular(999),
              ),
              child: pw.Text(
                'Scan to Mark Attendance',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Container(width: 14, height: 1.5, color: _gold),
          ],
        ),
        pw.SizedBox(height: 7),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: pw.BoxDecoration(
            color: _softCanvas,
            borderRadius: pw.BorderRadius.circular(12),
            border: pw.Border.all(color: _slateBorder, width: 1.1),
          ),
          child: pw.Column(
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 3.5,
                ),
                decoration: pw.BoxDecoration(
                  color: _royalBlue,
                  borderRadius: pw.BorderRadius.circular(999),
                ),
                child: pw.Text(
                  'How to Mark Attendance?',
                  style: pw.TextStyle(
                    fontSize: 9.8,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
              ),
              pw.SizedBox(height: 9),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: _stepItem(
                      number: '1',
                      icon: _buildCrest(image: brandCrest, size: 30),
                      title: 'Open Suneha Student App',
                      subtitle: step1Sub,
                    ),
                  ),
                  _verticalStepDivider(),
                  pw.Expanded(
                    child: _stepItem(
                      number: '2',
                      icon: pw.SvgImage(
                        svg: _stepScanBtnSvg,
                        width: 30,
                        height: 30,
                      ),
                      title: 'Tap on\nScan QR',
                      subtitle: 'My Library > Scan',
                    ),
                  ),
                  _verticalStepDivider(),
                  pw.Expanded(
                    child: _stepItem(
                      number: '3',
                      icon: pw.SvgImage(
                        svg: _stepMiniQrSvg,
                        width: 30,
                        height: 30,
                      ),
                      title: 'Scan this\nLibrary QR',
                      subtitle: step3Sub,
                    ),
                  ),
                  _verticalStepDivider(),
                  pw.Expanded(
                    child: _stepItem(
                      number: '4',
                      icon: pw.SvgImage(
                        svg: _stepCheckSvg,
                        width: 30,
                        height: 30,
                      ),
                      title: 'Confirm Your Attendance',
                      subtitle: step4Sub,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _verticalStepDivider() {
    return pw.Container(
      width: 0.8,
      height: 78,
      margin: const pw.EdgeInsets.only(top: 10),
      color: _slateBorder,
    );
  }

  static pw.Widget _stepItem({
    required String number,
    required pw.Widget icon,
    required String title,
    required String subtitle,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4),
      child: pw.Column(
        children: [
          pw.Container(
            width: 19,
            height: 19,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(
              color: _stepBlue,
              borderRadius: pw.BorderRadius.circular(999),
            ),
            child: pw.Text(
              number,
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Container(
            height: 32,
            alignment: pw.Alignment.center,
            child: icon,
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            title,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontSize: 8.6,
              fontWeight: pw.FontWeight.bold,
              color: _inkPrimary,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            subtitle,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(
              fontSize: 7.4,
              color: _inkSecondary,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildLocationFooterBanner({
    required String libraryTitle,
    required String libraryCode,
    required String address,
    required String phone,
    required String timings,
    required AttendanceSettingsModel settings,
  }) {
    final ownerMeta = <String>[
      if (phone.isNotEmpty) 'Helpline: $phone',
      if (timings.isNotEmpty) 'Hours: $timings',
    ].join('  |  ');

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: pw.BoxDecoration(
        color: _navyDark,
        borderRadius: pw.BorderRadius.circular(12),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.SvgImage(
            svg: _locationPinSvg,
            width: 20,
            height: 26,
          ),
          pw.SizedBox(width: 9),
          pw.Expanded(
            flex: 64,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  libraryTitle,
                  maxLines: 1,
                  style: pw.TextStyle(
                    fontSize: 11.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
                if (address.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    address,
                    maxLines: 2,
                    style: const pw.TextStyle(
                      fontSize: 8.5,
                      color: PdfColor.fromInt(0xffe0e7ff),
                    ),
                  ),
                ],
                if (ownerMeta.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    ownerMeta,
                    maxLines: 1,
                    style: pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: _amberSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
          pw.Container(
            width: 1,
            height: 36,
            margin: const pw.EdgeInsets.symmetric(horizontal: 10),
            color: const PdfColor.fromInt(0xff475569),
          ),
          pw.Expanded(
            flex: 36,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.SvgImage(
                  svg: _shieldCheckSvg,
                  width: 22,
                  height: 22,
                ),
                pw.SizedBox(width: 7),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Learn | Grow | Excel',
                        style: pw.TextStyle(
                          fontSize: 9.2,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Container(height: 1.6, color: _gold),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        libraryCode.isEmpty
                            ? 'Desk QR v${settings.qrVersion}'
                            : 'ID: $libraryCode | v${settings.qrVersion}',
                        style: const pw.TextStyle(
                          fontSize: 7.4,
                          color: PdfColor.fromInt(0xffc7d2fe),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildClosingSlogan({
    required AttendanceSettingsModel settings,
  }) {
    final modeNote = settings.qrMode == AttendanceQrMode.printedGps
        ? 'Keep Phone Location (GPS) & Camera ON  |  Powered by Suneha Technology'
        : 'Scan Daily Entry & Exit  |  Powered by Suneha Technology';
    return pw.Column(
      children: [
        pw.Text(
          'Thank You for Supporting Our Library',
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: 11.2,
            font: pw.Font.helveticaBoldOblique(),
            color: _navyDark,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          modeNote,
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(
            fontSize: 7.5,
            color: _inkMuted,
          ),
        ),
      ],
    );
  }

  /// Replaces common non-Latin-1 punctuation with ASCII equivalents so built-in
  /// PDF Helvetica fonts never drop glyphs.
  static String _pdfSafe(String raw) {
    return raw
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '|')
        .replaceAll('₹', 'Rs. ')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
