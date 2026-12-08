import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import '../services/friendly_error_message.dart';
import '../services/student_app_directory_service.dart';
import '../services/student_photo_service.dart';
import '../widgets/student_directory_theme.dart';
import 'student_requests_screen.dart';
import 'subscription/subscription_plan_screen.dart';
import 'subscription_access_gate.dart';

/// Premium Royal Blue Student App Setup screen backed by real Firestore/Cloud
/// Function listing data (`StudentAppDirectoryService`).
class StudentAppSetupScreen extends StatefulWidget {
  const StudentAppSetupScreen({
    super.key,
    this.initialTabIndex = 0,
    this.isReadOnlyOverride,
    this.loadSetupFn,
    this.saveListingFn,
    this.loadRequestsFn,
    this.approveRequestFn,
    this.quickApproveRequestFn,
    this.rejectRequestFn,
    this.loadLinkableStudentsFn,
    this.detectLocationFn,
    this.admitNewStudentFn,
    this.pickAndUploadPhotoFn,
  });

  final int initialTabIndex;
  final bool? isReadOnlyOverride;
  final Future<StudentAppSetupConfig> Function()? loadSetupFn;
  final Future<StudentAppSetupConfig> Function(StudentAppSetupConfig config)?
      saveListingFn;
  final Future<List<OwnerJoinRequestItem>> Function()? loadRequestsFn;
  final Future<void> Function(String requestId, String studentId)?
      approveRequestFn;
  final Future<String> Function(OwnerJoinRequestItem req)?
      quickApproveRequestFn;
  final Future<void> Function(String requestId, String note)? rejectRequestFn;
  final Future<List<LinkableLibraryStudent>> Function()? loadLinkableStudentsFn;
  final Future<({double lat, double lng})> Function()? detectLocationFn;
  final Future<String?> Function(OwnerJoinRequestItem req)? admitNewStudentFn;
  final Future<String?> Function(ImageSource source)? pickAndUploadPhotoFn;

  @override
  State<StudentAppSetupScreen> createState() => _StudentAppSetupScreenState();
}

class _StudentAppSetupScreenState extends State<StudentAppSetupScreen> {
  static const int _maxLibraryPhotos = 4;

  static const Map<String, IconData> _facilityIcons = <String, IconData>{
    'Wi-Fi': Icons.wifi_rounded,
    'Air conditioning': Icons.ac_unit_rounded,
    'Power backup': Icons.bolt_rounded,
    '24x7': Icons.schedule_rounded,
    'Lockers': Icons.lock_outline_rounded,
    'RO Water': Icons.water_drop_outlined,
    'CCTV': Icons.videocam_outlined,
    'Separate for Girls': Icons.female_rounded,
    'Discussion Room': Icons.forum_outlined,
    'Parking': Icons.local_parking_rounded,
    'Cafeteria': Icons.local_cafe_outlined,
    'Newspaper/Magazines': Icons.newspaper_rounded,
  };

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDetectingGps = false;
  bool _isUploadingPhoto = false;
  String? _loadError;

  StudentAppSetupConfig _config = const StudentAppSetupConfig();

  final TextEditingController _libraryCodeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _stateController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _timingsController = TextEditingController();
  final TextEditingController _feeController = TextEditingController();

  double? _lat;
  double? _lng;
  bool _isPublished = false;
  bool _shareShifts = true;
  bool _shareRooms = true;
  bool _acceptingRequests = true;
  bool _showSeatAvailability = true;
  Set<String> _selectedFacilities = <String>{};
  List<String> _photoUrls = <String>[];

  @override
  void initState() {
    super.initState();
    if (widget.initialTabIndex == 0) {
      _loadSetup();
    }
  }

  @override
  void dispose() {
    for (final ctrl in [
      _libraryCodeController,
      _nameController,
      _descController,
      _addressController,
      _cityController,
      _stateController,
      _pincodeController,
      _phoneController,
      _timingsController,
      _feeController,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  bool _effectiveReadOnly(BuildContext context) {
    if (widget.isReadOnlyOverride != null) return widget.isReadOnlyOverride!;
    final scopeReadOnly = context
            .dependOnInheritedWidgetOfExactType<SubscriptionAccessScope>()
            ?.access
            .isReadOnly ??
        false;
    return scopeReadOnly ||
        !_config.subscriptionActive ||
        !_config.planIncludesStudentApp;
  }

  bool get _hasUnsavedChanges {
    final initFee = _config.monthlyFee?.toString() ?? '';
    return _isPublished != _config.isPublished ||
        _shareShifts != _config.shareShifts ||
        _shareRooms != _config.shareRooms ||
        _acceptingRequests != _config.acceptingJoinRequests ||
        _showSeatAvailability != _config.showLiveSeatAvailability ||
        _libraryCodeController.text.trim() != _config.libraryCode.trim() ||
        _nameController.text.trim() != _config.name.trim() ||
        _descController.text.trim() != _config.description.trim() ||
        _addressController.text.trim() != _config.address.trim() ||
        _cityController.text.trim() != _config.city.trim() ||
        _stateController.text.trim() != _config.state.trim() ||
        _pincodeController.text.trim() != _config.pincode.trim() ||
        _phoneController.text.trim() != _config.contactPhone.trim() ||
        _timingsController.text.trim() != _config.timings.trim() ||
        _feeController.text.trim() != initFee ||
        _lat != _config.lat ||
        _lng != _config.lng ||
        !setEquals(_selectedFacilities, _config.facilities.toSet()) ||
        !listEquals(_photoUrls, _config.photoUrls);
  }

  void _applySetupToState(StudentAppSetupConfig cfg) {
    _config = cfg;
    _isPublished = cfg.isPublished;
    _shareShifts = cfg.shareShifts;
    _shareRooms = cfg.shareRooms;
    _acceptingRequests = cfg.acceptingJoinRequests;
    _showSeatAvailability = cfg.showLiveSeatAvailability;
    _lat = cfg.lat;
    _lng = cfg.lng;
    _selectedFacilities = Set<String>.from(cfg.facilities);
    _photoUrls = List<String>.from(cfg.photoUrls);
    _libraryCodeController.text = cfg.libraryCode;
    _nameController.text = cfg.name;
    _descController.text = cfg.description;
    _addressController.text = cfg.address;
    _cityController.text = cfg.city;
    _stateController.text = cfg.state;
    _pincodeController.text = cfg.pincode;
    _phoneController.text = cfg.contactPhone;
    _timingsController.text = cfg.timings;
    _feeController.text = cfg.monthlyFee?.toString() ?? '';
  }

  Future<void> _loadSetup() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final cfg = widget.loadSetupFn != null
          ? await widget.loadSetupFn!()
          : await StudentAppDirectoryService.instance.loadSetup();
      if (!mounted) return;
      setState(() {
        _applySetupToState(cfg);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = friendlyErrorMessage(
          e,
          fallback: 'Unable to load Student App settings.',
        );
        _isLoading = false;
      });
    }
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _detectCurrentCoords() async {
    if (_isDetectingGps) return;
    setState(() => _isDetectingGps = true);
    try {
      final ({double lat, double lng}) coords;
      if (widget.detectLocationFn != null) {
        coords = await widget.detectLocationFn!();
      } else {
        final enabled = await Geolocator.isLocationServiceEnabled();
        if (!enabled) {
          throw Exception('Please enable phone GPS / Location first.');
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission != LocationPermission.always &&
            permission != LocationPermission.whileInUse) {
          throw Exception('Location permission is needed to detect GPS.');
        }
        Position? pos;
        try {
          pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.high,
            timeLimit: const Duration(seconds: 12),
          );
        } catch (_) {
          pos = await Geolocator.getLastKnownPosition();
          if (pos == null) rethrow;
        }
        final resolved = pos;
        coords = (lat: resolved.latitude, lng: resolved.longitude);
      }
      if (!mounted) return;
      setState(() {
        _lat = coords.lat;
        _lng = coords.lng;
      });
      _showMsg('Library GPS pinned cleanly.');
    } catch (e) {
      if (mounted) {
        _showMsg(
          friendlyErrorMessage(e, fallback: 'Could not detect GPS location.'),
        );
      }
    } finally {
      if (mounted) setState(() => _isDetectingGps = false);
    }
  }

  Future<bool> _saveListing({bool? forcePublished}) async {
    if (_isSaving) return false;

    final targetPublished = forcePublished ?? _isPublished;
    final cleanCode = _libraryCodeController.text.trim();
    final codeError = StudentAppSetupConfig.validateLibraryCode(cleanCode);
    if (codeError != null) {
      _showMsg(codeError);
      return false;
    }
    final name = _nameController.text.trim();
    final city = _cityController.text.trim();
    if (targetPublished && name.length < 2) {
      _showMsg('Enter Library Name before publishing to Suneha Student.');
      return false;
    }
    if (targetPublished && city.length < 2) {
      _showMsg('Enter City so nearby students can find your library.');
      return false;
    }

    final rawFee = _feeController.text.trim();
    final fee = rawFee.isEmpty ? null : int.tryParse(rawFee);
    if (rawFee.isNotEmpty && (fee == null || fee < 0)) {
      _showMsg('Monthly fee must be a valid non-negative number.');
      return false;
    }

    final nextCfg = _config.copyWith(
      libraryCode: cleanCode.isEmpty ? null : cleanCode,
      isPublished: targetPublished,
      shareShifts: _shareShifts,
      shareRooms: _shareRooms,
      acceptingJoinRequests: _acceptingRequests,
      showLiveSeatAvailability: _showSeatAvailability,
      name: name,
      description: _descController.text.trim(),
      address: _addressController.text.trim(),
      city: city,
      state: _stateController.text.trim(),
      pincode: _pincodeController.text.trim(),
      contactPhone: _phoneController.text.trim(),
      timings: _timingsController.text.trim().isEmpty
          ? '6:00 AM – 10:00 PM'
          : _timingsController.text.trim(),
      monthlyFee: fee,
      clearMonthlyFee: fee == null,
      lat: _lat,
      lng: _lng,
      clearCoords: _lat == null || _lng == null,
      facilities: _selectedFacilities.toList(growable: false),
      coverPhotoUrl: _photoUrls.isNotEmpty ? _photoUrls.first : '',
      photoUrls: List<String>.unmodifiable(_photoUrls),
    );

    setState(() => _isSaving = true);
    try {
      final saved = widget.saveListingFn != null
          ? await widget.saveListingFn!(nextCfg)
          : await StudentAppDirectoryService.instance.saveListing(nextCfg);
      if (!mounted) return false;
      setState(() {
        _applySetupToState(saved);
        _isSaving = false;
      });
      _showMsg(
        saved.isPublished
            ? 'Published to Suneha Student app!'
            : 'Saved as Draft (not visible in search yet).',
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _isSaving = false);
      _showMsg(friendlyErrorMessage(e, fallback: 'Could not save settings.'));
      return false;
    }
  }

  Future<String?> _defaultPickAndUploadPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1280,
      maxHeight: 1280,
    );
    if (picked == null) return null;
    final prepared =
        await StudentPhotoService.instance.prepareForUpload(File(picked.path));
    final bytes = await prepared.readAsBytes();
    final encoded = base64Encode(bytes);
    return StudentAppDirectoryService.instance.uploadLibraryPhoto(encoded);
  }

  Future<void> _pickAndAddPhoto(
    DirectoryUiPalette palette,
    VoidCallback refreshSheet,
  ) async {
    if (_isUploadingPhoto || _photoUrls.length >= _maxLibraryPhotos) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add Library Photo',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const ValueKey('photo-source-gallery'),
                leading:
                    Icon(Icons.photo_library_outlined, color: palette.primary),
                title: Text(
                  'Choose from Gallery',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
              ),
              ListTile(
                key: const ValueKey('photo-source-camera'),
                leading:
                    Icon(Icons.camera_alt_outlined, color: palette.primary),
                title: Text(
                  'Take Photo',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    setState(() => _isUploadingPhoto = true);
    refreshSheet();
    try {
      final url = widget.pickAndUploadPhotoFn != null
          ? await widget.pickAndUploadPhotoFn!(source)
          : await _defaultPickAndUploadPhoto(source);
      if (!mounted) return;
      final cleanUrl = url?.trim() ?? '';
      if (cleanUrl.isNotEmpty && !_photoUrls.contains(cleanUrl)) {
        setState(() {
          _photoUrls = <String>[..._photoUrls, cleanUrl]
              .take(_maxLibraryPhotos)
              .toList(growable: false);
        });
      }
    } catch (e) {
      if (mounted) {
        _showMsg(friendlyErrorMessage(e, fallback: 'Could not upload photo.'));
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingPhoto = false);
        refreshSheet();
      }
    }
  }

  Future<void> _openEditProfileSheet(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          final sheetWidth =
              (MediaQuery.sizeOf(ctx).width - 40).clamp(240.0, 560.0);
          final tileWidth = sheetWidth < 360
              ? ((sheetWidth - 10) / 2).clamp(96.0, 146.0)
              : 112.0;

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + bottomInset),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sheetHandle(palette),
                    Text(
                      'Edit Public Library Profile',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Library Photos (Optional)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${_photoUrls.length}/$_maxLibraryPhotos',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: palette.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (int i = 0; i < _photoUrls.length; i++)
                          _buildPhotoTile(
                            palette,
                            url: _photoUrls[i],
                            index: i,
                            width: tileWidth,
                            isReadOnly: isReadOnly,
                            onSetCover: () {
                              final chosen = _photoUrls[i];
                              setState(() {
                                _photoUrls = <String>[
                                  chosen,
                                  ..._photoUrls.where((u) => u != chosen),
                                ];
                              });
                              setSheetState(() {});
                            },
                            onRemove: () {
                              setState(() {
                                _photoUrls = List<String>.from(_photoUrls)
                                  ..removeAt(i);
                              });
                              setSheetState(() {});
                            },
                          ),
                        if (_photoUrls.length < _maxLibraryPhotos &&
                            !isReadOnly)
                          SizedBox(
                            width: tileWidth,
                            height: 88,
                            child: Material(
                              color: palette.inputFill,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                key: const ValueKey('add-library-photo-button'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: _isUploadingPhoto
                                    ? null
                                    : () => _pickAndAddPhoto(
                                          palette,
                                          () => setSheetState(() {}),
                                        ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: palette.softAccentBorder,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (_isUploadingPhoto)
                                        SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: palette.primary,
                                          ),
                                        )
                                      else
                                        Icon(
                                          Icons.add_a_photo_outlined,
                                          size: 20,
                                          color: palette.primary,
                                        ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _isUploadingPhoto
                                            ? 'Uploading...'
                                            : 'Add Photo',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: palette.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _field(
                      palette,
                      fieldKey: const ValueKey('edit-public-library-id-field'),
                      controller: _libraryCodeController,
                      label: 'Library ID',
                      hint: 'e.g. SUN00001 or SUNEHA01',
                      helperText:
                          'Auto-created for your library. You can customize it (3–24 letters, numbers, - or _).',
                      icon: Icons.tag_rounded,
                      enabled: !isReadOnly,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    _field(
                      palette,
                      controller: _nameController,
                      label: 'Library Name *',
                      icon: Icons.storefront_outlined,
                      enabled: !isReadOnly,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    _field(
                      palette,
                      controller: _descController,
                      label: 'About Your Library',
                      hint:
                          'Quiet study environment, separate cabins, RO water',
                      icon: Icons.notes_rounded,
                      maxLines: 2,
                      enabled: !isReadOnly,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    _field(
                      palette,
                      controller: _addressController,
                      label: 'Complete Address',
                      icon: Icons.place_outlined,
                      enabled: !isReadOnly,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    buildResponsiveFieldPair(
                      ctx,
                      availableWidth: sheetWidth,
                      first: _field(
                        palette,
                        controller: _cityController,
                        label: 'City / District *',
                        icon: Icons.location_city_outlined,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                      second: _field(
                        palette,
                        controller: _pincodeController,
                        label: 'PIN Code',
                        icon: Icons.pin_drop_outlined,
                        keyboardType: TextInputType.number,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildResponsiveFieldPair(
                      ctx,
                      availableWidth: sheetWidth,
                      first: _field(
                        palette,
                        controller: _stateController,
                        label: 'State',
                        icon: Icons.map_outlined,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                      second: _field(
                        palette,
                        controller: _phoneController,
                        label: 'Inquiry Phone',
                        icon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 12),
                    buildResponsiveFieldPair(
                      ctx,
                      availableWidth: sheetWidth,
                      firstFlex: 3,
                      secondFlex: 2,
                      first: _field(
                        palette,
                        controller: _timingsController,
                        label: 'Opening & Closing Time',
                        icon: Icons.schedule_rounded,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                      second: _field(
                        palette,
                        controller: _feeController,
                        label: 'Monthly Fees (₹)',
                        icon: Icons.currency_rupee_rounded,
                        keyboardType: TextInputType.number,
                        enabled: !isReadOnly,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Facilities (${_selectedFacilities.length})',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: (isReadOnly || _isDetectingGps)
                                ? null
                                : () async {
                                    await _detectCurrentCoords();
                                    if (sheetCtx.mounted) setSheetState(() {});
                                  },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: Icon(
                              Icons.my_location_rounded,
                              size: 16,
                              color: palette.primary,
                            ),
                            label: Text(
                              _isDetectingGps
                                  ? 'Detecting...'
                                  : ((_lat != null && _lng != null)
                                      ? 'GPS Pinned ✓'
                                      : 'Pin Library GPS'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children:
                          StudentAppSetupConfig.facilityCatalog.map((facility) {
                        final selected = _selectedFacilities.contains(facility);
                        final icon = _facilityIcons[facility] ??
                            Icons.check_circle_outline_rounded;
                        return FilterChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            icon,
                            size: 15,
                            color: selected
                                ? palette.primary
                                : palette.textSecondary,
                          ),
                          label: Text(
                            facility,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          selected: selected,
                          selectedColor: palette.softAccentBg,
                          checkmarkColor: palette.primary,
                          side: BorderSide(
                            color:
                                selected ? palette.primary : palette.cardBorder,
                          ),
                          onSelected: isReadOnly
                              ? null
                              : (val) {
                                  setState(() {
                                    if (val) {
                                      _selectedFacilities.add(facility);
                                    } else {
                                      _selectedFacilities.remove(facility);
                                    }
                                  });
                                  setSheetState(() {});
                                },
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: palette.cardBorder),
                    SwitchListTile.adaptive(
                      key: const ValueKey('toggle-share-shifts'),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: palette.onPrimary,
                      activeTrackColor: palette.primary,
                      title: Text(
                        'Show Shifts & Fees',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: palette.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${_config.shiftOptions.length} active shifts synced',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                      value: _shareShifts,
                      onChanged: isReadOnly
                          ? null
                          : (v) {
                              setState(() => _shareShifts = v);
                              setSheetState(() {});
                            },
                    ),
                    SwitchListTile.adaptive(
                      key: const ValueKey('toggle-share-rooms'),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: palette.onPrimary,
                      activeTrackColor: palette.primary,
                      title: Text(
                        'Show Rooms & Available Seats',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: palette.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${_config.roomOptions.length} rooms synced',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                      value: _shareRooms,
                      onChanged: isReadOnly
                          ? null
                          : (v) {
                              setState(() => _shareRooms = v);
                              setSheetState(() {});
                            },
                    ),
                    SwitchListTile.adaptive(
                      key: const ValueKey('toggle-show-seats-count'),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: palette.onPrimary,
                      activeTrackColor: palette.primary,
                      title: Text(
                        'Show Live Available Seats',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: palette.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        'Currently ${_config.availableSeats} / ${_config.totalSeats} seats vacant',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                      value: _showSeatAvailability,
                      onChanged: isReadOnly
                          ? null
                          : (v) {
                              setState(() => _showSeatAvailability = v);
                              setSheetState(() {});
                            },
                    ),
                    if (!isReadOnly) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          key: const ValueKey('save-profile-sheet-button'),
                          onPressed: _isSaving
                              ? null
                              : () async {
                                  final ok = await _saveListing();
                                  if (ok && sheetCtx.mounted) {
                                    Navigator.pop(sheetCtx);
                                  }
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primary,
                            foregroundColor: palette.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            _isSaving ? 'Saving...' : 'Save Profile',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPhotoTile(
    DirectoryUiPalette palette, {
    required String url,
    required int index,
    required double width,
    required bool isReadOnly,
    required VoidCallback onSetCover,
    required VoidCallback onRemove,
  }) {
    final isCover = index == 0;
    return SizedBox(
      width: width,
      height: 88,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              color: palette.inputFill,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isCover ? palette.primary : palette.cardBorder,
                width: isCover ? 2 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12.5),
              child: Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(
                  child: Icon(
                    Icons.local_library_outlined,
                    size: 24,
                    color: palette.accentIcon,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 6,
            bottom: 6,
            child: isCover
                ? Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'COVER',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        color: palette.onPrimary,
                      ),
                    ),
                  )
                : (!isReadOnly
                    ? InkWell(
                        key: ValueKey('set-cover-photo-$index'),
                        onTap: onSetCover,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Set Cover',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink()),
          ),
          if (!isReadOnly)
            Positioned(
              top: 4,
              right: 4,
              child: InkWell(
                key: ValueKey('remove-library-photo-$index'),
                onTap: onRemove,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openPreviewSheet(DirectoryUiPalette palette) {
    final name = _nameController.text.trim().isEmpty
        ? 'Your Library Name'
        : _nameController.text.trim();
    final locationParts = [
      if (_addressController.text.trim().isNotEmpty)
        _addressController.text.trim(),
      if (_cityController.text.trim().isNotEmpty) _cityController.text.trim(),
      if (_stateController.text.trim().isNotEmpty) _stateController.text.trim(),
      if (_pincodeController.text.trim().isNotEmpty)
        _pincodeController.text.trim(),
    ].join(', ');
    final fee = int.tryParse(_feeController.text.trim());
    final canAppear = _isPublished &&
        _config.subscriptionActive &&
        _config.planIncludesStudentApp;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(palette),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Suneha Student Preview',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: canAppear ? palette.successBg : palette.warningBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      canAppear ? 'PUBLISHED' : 'DRAFT',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: canAppear
                            ? palette.successText
                            : palette.warningText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              buildDirectoryCard(
                palette,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _libraryAvatar(palette, size: 54),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15.5,
                                  color: palette.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                locationParts.isEmpty
                                    ? 'Add complete address in Public Library Profile'
                                    : locationParts,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_descController.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        _descController.text.trim(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (fee != null && fee > 0)
                          Chip(
                            label: Text('₹$fee / month',
                                style: const TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                          ),
                        Chip(
                          label: Text(_timingsController.text.trim(),
                              style: const TextStyle(fontSize: 11.5)),
                          visualDensity: VisualDensity.compact,
                        ),
                        if (_showSeatAvailability)
                          Chip(
                            label: Text(
                              '${_config.availableSeats} / ${_config.totalSeats} seats free',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    if (_selectedFacilities.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _selectedFacilities
                            .take(6)
                            .map(
                              (f) => Chip(
                                label: Text(f,
                                    style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              ),
                            )
                            .toList(growable: false),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openRequestsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudentRequestsScreen(
          isReadOnlyOverride: widget.isReadOnlyOverride,
          loadRequestsFn: widget.loadRequestsFn,
          approveRequestFn: widget.approveRequestFn,
          quickApproveRequestFn: widget.quickApproveRequestFn,
          rejectRequestFn: widget.rejectRequestFn,
          loadLinkableStudentsFn: widget.loadLinkableStudentsFn,
          admitNewStudentFn: widget.admitNewStudentFn,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.initialTabIndex == 1) {
      return StudentRequestsScreen(
        isReadOnlyOverride: widget.isReadOnlyOverride,
        loadRequestsFn: widget.loadRequestsFn,
        approveRequestFn: widget.approveRequestFn,
        quickApproveRequestFn: widget.quickApproveRequestFn,
        rejectRequestFn: widget.rejectRequestFn,
        loadLinkableStudentsFn: widget.loadLinkableStudentsFn,
        admitNewStudentFn: widget.admitNewStudentFn,
      );
    }

    final palette = DirectoryUiPalette.of(context);
    final isReadOnly = _effectiveReadOnly(context);

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: palette.appBarBg,
        foregroundColor: palette.headerForeground,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Student App',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            Text(
              'Connect your library with students',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: palette.headerForeground.withValues(alpha: 0.88),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('student-app-requests-bell'),
            tooltip: 'Student Requests',
            onPressed: _openRequestsScreen,
            icon: const Icon(Icons.notifications_outlined),
          ),
        ],
      ),
      bottomNavigationBar: (!_isLoading && _loadError == null)
          ? _buildStickyBottomBar(palette, isReadOnly: isReadOnly)
          : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : (_loadError != null
              ? buildDirectoryErrorState(
                  palette,
                  message: _loadError!,
                  onRetry: _loadSetup,
                )
              : _buildBody(palette, isReadOnly: isReadOnly)),
    );
  }

  Widget _buildStickyBottomBar(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    final String publishLabel;
    final bool targetPublishOnTap;
    if (_isSaving) {
      publishLabel = 'Publishing...';
      targetPublishOnTap = _isPublished;
    } else if (_isPublished && !_hasUnsavedChanges) {
      publishLabel = 'Published';
      targetPublishOnTap = true;
    } else if (_config.isPublished && !_isPublished) {
      publishLabel = 'Save as Draft';
      targetPublishOnTap = false;
    } else {
      publishLabel = 'Publish Library';
      targetPublishOnTap = true;
    }

    return Container(
      decoration: BoxDecoration(
        color: palette.cardBg,
        border: Border(top: BorderSide(color: palette.cardBorder)),
        boxShadow: palette.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0a0f172a),
                  blurRadius: 12,
                  offset: Offset(0, -3),
                ),
              ],
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      child: LayoutBuilder(
        builder: (ctx, constraints) => buildResponsiveFieldPair(
          ctx,
          availableWidth: constraints.maxWidth,
          firstFlex: 1,
          secondFlex: 1,
          first: SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              key: const ValueKey('preview-student-app-button'),
              onPressed: () => _openPreviewSheet(palette),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.primary,
                side: BorderSide(color: palette.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Preview Student View',
                  maxLines: 1,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ),
          ),
          second: SizedBox(
            height: 48,
            child: FilledButton.icon(
              key: const ValueKey('save-student-app-listing-button'),
              onPressed: (isReadOnly || _isSaving)
                  ? null
                  : () => _saveListing(forcePublished: targetPublishOnTap),
              style: FilledButton.styleFrom(
                backgroundColor: _isPublished && !_hasUnsavedChanges
                    ? const Color(0xff16a34a)
                    : palette.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      _isPublished && !_hasUnsavedChanges
                          ? Icons.check_circle_outline_rounded
                          : Icons.publish_rounded,
                      size: 18,
                    ),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  publishLabel,
                  maxLines: 1,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    final planMissingFeature = !_config.planIncludesStudentApp;
    final subExpired =
        !_config.subscriptionActive || (widget.isReadOnlyOverride ?? false);

    return RefreshIndicator(
      onRefresh: _loadSetup,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 780;
          final horizPad = constraints.maxWidth < 360 ? 12.0 : 16.0;
          final maxWidth = isWide ? 1040.0 : 620.0;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizPad, 16, horizPad, 28),
                children: [
                  if (planMissingFeature || subExpired) ...[
                    _buildEntitlementBanner(
                      palette,
                      planMissingFeature: planMissingFeature,
                    ),
                    const SizedBox(height: 14),
                  ],
                  _buildWelcomeCard(palette),
                  const SizedBox(height: 14),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              _buildPublishingCard(
                                palette,
                                isReadOnly: isReadOnly,
                              ),
                              const SizedBox(height: 14),
                              _buildJoiningSettingsCard(
                                palette,
                                isReadOnly: isReadOnly,
                              ),
                              const SizedBox(height: 14),
                              _buildHowItWorksCard(palette),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 6,
                          child: _buildPublicProfileCard(
                            palette,
                            isReadOnly: isReadOnly,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _buildPublishingCard(palette, isReadOnly: isReadOnly),
                    const SizedBox(height: 14),
                    _buildPublicProfileCard(palette, isReadOnly: isReadOnly),
                    const SizedBox(height: 14),
                    _buildJoiningSettingsCard(palette, isReadOnly: isReadOnly),
                    const SizedBox(height: 14),
                    _buildHowItWorksCard(palette),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildWelcomeCard(DirectoryUiPalette palette) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.isDark
            ? palette.primary.withValues(alpha: 0.14)
            : const Color(0xfff0f6ff),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: palette.isDark
              ? palette.primary.withValues(alpha: 0.35)
              : const Color(0xffdbeafe),
        ),
        boxShadow: palette.isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0a2563eb),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Make Your Library Visible',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Let students discover your library and send join requests through Suneha Student.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.38,
                    fontWeight: FontWeight.w500,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _LibraryDiscoveryIllustration(
            primary: palette.primary,
            accent: palette.accentIcon,
          ),
        ],
      ),
    );
  }

  Widget _buildPublishingCard(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    final displayName = _nameController.text.trim().isEmpty
        ? 'Your Library'
        : _nameController.text.trim();
    final isLive = _isPublished &&
        _config.subscriptionActive &&
        _config.planIncludesStudentApp;

    return buildDirectoryCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _libraryAvatar(palette, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 2,
                      children: [
                        Text(
                          _libraryCodeController.text.trim().isEmpty
                              ? 'ID: Pending'
                              : 'ID: ${_libraryCodeController.text.trim()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.textSecondary,
                          ),
                        ),
                        if (_libraryCodeController.text.trim().isNotEmpty)
                          InkWell(
                            key: const ValueKey('copy-library-id-button'),
                            borderRadius: BorderRadius.circular(6),
                            onTap: () async {
                              final code = _libraryCodeController.text.trim();
                              await Clipboard.setData(
                                ClipboardData(text: code),
                              );
                              if (!mounted) return;
                              _showMsg('Library ID copied: $code');
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                Icons.copy_rounded,
                                size: 14.5,
                                color: palette.primary,
                              ),
                            ),
                          ),
                        if (!isReadOnly)
                          InkWell(
                            key: const ValueKey('quick-edit-library-id-button'),
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _openEditProfileSheet(
                              palette,
                              isReadOnly: isReadOnly,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 14.5,
                                color: palette.accentIcon,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: const ValueKey('publishing-status-badge'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isLive ? palette.successBg : palette.warningBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color:
                        isLive ? palette.successBorder : palette.warningBorder,
                  ),
                ),
                child: Text(
                  isLive ? 'Published' : 'Draft',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isLive ? palette.successText : palette.warningText,
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 22, color: palette.cardBorder),
          SwitchListTile.adaptive(
            key: const ValueKey('toggle-publish-library'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: palette.onPrimary,
            activeTrackColor: palette.primary,
            title: Text(
              'Show Library in Suneha Student',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              _isPublished
                  ? 'Students searching nearby can view your public listing'
                  : 'Turn ON to make your library visible to nearby students',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
            value: _isPublished,
            onChanged:
                isReadOnly ? null : (v) => setState(() => _isPublished = v),
          ),
        ],
      ),
    );
  }

  Widget _buildPublicProfileCard(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    final name = _nameController.text.trim();
    final fullAddress = [
      if (_addressController.text.trim().isNotEmpty)
        _addressController.text.trim(),
      if (_cityController.text.trim().isNotEmpty) _cityController.text.trim(),
      if (_stateController.text.trim().isNotEmpty) _stateController.text.trim(),
      if (_pincodeController.text.trim().isNotEmpty)
        _pincodeController.text.trim(),
    ].join(', ');
    final fee = int.tryParse(_feeController.text.trim());
    final hasGps = _lat != null && _lng != null;

    return buildDirectoryCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.storefront_outlined, size: 20, color: palette.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Public Library Profile',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                key: const ValueKey('edit-public-profile-button'),
                onPressed: () =>
                    _openEditProfileSheet(palette, isReadOnly: isReadOnly),
                style: TextButton.styleFrom(
                  foregroundColor: palette.primary,
                  backgroundColor: palette.softAccentBg,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(
                  isReadOnly ? 'View' : 'Edit',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_photoUrls.isNotEmpty) ...[
            SizedBox(
              height: 62,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _photoUrls.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) => Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _photoUrls[idx],
                        width: 62,
                        height: 62,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: 62,
                          height: 62,
                          color: palette.inputFill,
                          child: Icon(
                            Icons.local_library_outlined,
                            color: palette.accentIcon,
                          ),
                        ),
                      ),
                    ),
                    if (idx == 0)
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: palette.primary,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'COVER',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _profileRow(
            palette,
            icon: Icons.badge_outlined,
            label: 'Library Name',
            value: name.isEmpty ? 'Tap Edit to add name' : name,
          ),
          const SizedBox(height: 10),
          _profileRow(
            palette,
            icon: Icons.location_on_outlined,
            label: 'Address, City & State',
            value:
                fullAddress.isEmpty ? 'Tap Edit to add address' : fullAddress,
          ),
          if (_descController.text.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            _profileRow(
              palette,
              icon: Icons.info_outline_rounded,
              label: 'About Your Library',
              value: _descController.text.trim(),
            ),
          ],
          const SizedBox(height: 10),
          _profileRow(
            palette,
            icon: Icons.event_seat_outlined,
            label: 'Available Seats',
            value: _showSeatAvailability
                ? '${_config.availableSeats} / ${_config.totalSeats} seats vacant'
                : '${_config.totalSeats} total seats (live vacant count hidden)',
          ),
          const SizedBox(height: 10),
          _profileRow(
            palette,
            icon: Icons.schedule_rounded,
            label: 'Opening & Closing Time',
            value: _timingsController.text.trim().isEmpty
                ? '6:00 AM – 10:00 PM'
                : _timingsController.text.trim(),
          ),
          const SizedBox(height: 10),
          _profileRow(
            palette,
            icon: Icons.currency_rupee_rounded,
            label: 'Monthly Fees',
            value: fee != null && fee > 0
                ? '₹$fee / month'
                : (_shareShifts && _config.shiftOptions.isNotEmpty
                    ? 'Synced from ${_config.shiftOptions.length} shifts'
                    : 'Tap Edit to set monthly fee'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.my_location_rounded,
                size: 17,
                color: hasGps ? palette.successText : palette.warningText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GPS Distance Pin',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textSecondary,
                      ),
                    ),
                    Text(
                      hasGps
                          ? 'GPS Pinned ✓ (Accurate distance active)'
                          : 'Not pinned yet — tap Detect GPS',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color:
                            hasGps ? palette.successText : palette.warningText,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isReadOnly)
                TextButton(
                  key: const ValueKey('detect-gps-button'),
                  onPressed: _isDetectingGps ? null : _detectCurrentCoords,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    _isDetectingGps
                        ? 'Detecting...'
                        : (hasGps ? 'Update GPS' : 'Detect GPS'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.cardBorder),
          const SizedBox(height: 10),
          Text(
            'Facilities',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          if (_selectedFacilities.isEmpty)
            Text(
              'No facilities selected yet — tap Edit to add Wi-Fi, AC, CCTV and more.',
              style: TextStyle(fontSize: 12.5, color: palette.textSecondary),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _selectedFacilities
                  .map(
                    (f) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.softAccentBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.softAccentBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _facilityIcons[f] ??
                                Icons.check_circle_outline_rounded,
                            size: 13.5,
                            color: palette.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            f,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: palette.accentText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
        ],
      ),
    );
  }

  Widget _buildJoiningSettingsCard(
    DirectoryUiPalette palette, {
    required bool isReadOnly,
  }) {
    return buildDirectoryCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.how_to_reg_outlined,
                size: 20,
                color: palette.accentIcon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Student Joining Settings',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            key: const ValueKey('toggle-accept-requests'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: palette.onPrimary,
            activeTrackColor: palette.primary,
            title: Text(
              'Allow students to send join requests',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              _acceptingRequests
                  ? 'Verified Suneha Student users can apply to join'
                  : 'Paused — library stays visible without new join requests',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
            value: _acceptingRequests,
            onChanged: isReadOnly
                ? null
                : (v) => setState(() => _acceptingRequests = v),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.isDark
                  ? palette.accentIcon.withValues(alpha: 0.14)
                  : const Color(0xfff5f3ff),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: palette.isDark
                    ? palette.accentIcon.withValues(alpha: 0.35)
                    : const Color(0xffddd6fe),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 16,
                      color: palette.accentIcon,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Membership approval',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textPrimary,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: palette.accentIcon.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Owner approval required',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: palette.accentIcon,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Requests arrive in Student Requests inside your Menu Drawer. You review details and approve with 1 tap before any seat or attendance unlocks.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHowItWorksCard(DirectoryUiPalette palette) {
    return buildDirectoryCard(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.route_outlined,
                size: 20,
                color: palette.accentIcon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'How It Works',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _howItWorksStep(
            palette,
            stepNumber: '1',
            icon: Icons.travel_explore_rounded,
            color: palette.primary,
            title: 'Students discover your library.',
            subtitle: 'Listed with your photos, timings, fees and facilities.',
          ),
          _howItWorksArrow(palette),
          _howItWorksStep(
            palette,
            stepNumber: '2',
            icon: Icons.send_rounded,
            color: palette.accentIcon,
            title: 'Students send a join request.',
            subtitle: 'New admissions or existing seat-claim verification.',
          ),
          _howItWorksArrow(palette),
          _howItWorksStep(
            palette,
            stepNumber: '3',
            icon: Icons.verified_rounded,
            color: const Color(0xff16a34a),
            title: 'Owner approves the request.',
            subtitle: '1-tap approval links seat & QR attendance securely.',
          ),
        ],
      ),
    );
  }

  Widget _howItWorksStep(
    DirectoryUiPalette palette, {
    required String stepNumber,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 19, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$stepNumber. $title',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _howItWorksArrow(DirectoryUiPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(left: 10, top: 4, bottom: 4),
      child: Icon(
        Icons.arrow_downward_rounded,
        size: 16,
        color: palette.textSecondary.withValues(alpha: 0.65),
      ),
    );
  }

  Widget _profileRow(
    DirectoryUiPalette palette, {
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 17, color: palette.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _libraryAvatar(DirectoryUiPalette palette, {required double size}) {
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.softAccentBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.softAccentBorder),
      ),
      child: Icon(
        Icons.local_library_rounded,
        color: palette.primary,
        size: size * 0.52,
      ),
    );
    if (_photoUrls.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          _photoUrls.first,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }

  Widget _buildEntitlementBanner(
    DirectoryUiPalette palette, {
    required bool planMissingFeature,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.warningBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.warningBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            planMissingFeature
                ? Icons.workspace_premium_rounded
                : Icons.lock_clock_rounded,
            color: palette.warningText,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  planMissingFeature
                      ? 'Plan Upgrade Required for Student App'
                      : 'Subscription Expired (Read-Only)',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13.5,
                    color: palette.warningText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  planMissingFeature
                      ? 'Your current ${_config.planName.isEmpty ? 'plan' : _config.planName} does not include Student App listing. Upgrade to appear in Student App search.'
                      : 'Your listing & settings are safely backed up, but hidden until your subscription is renewed.',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SubscriptionPlanScreen(),
                      ),
                    );
                  },
                  child: Text(planMissingFeature ? 'View Plans' : 'Renew Plan'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetHandle(DirectoryUiPalette palette) {
    return Center(
      child: Container(
        width: 38,
        height: 4,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: palette.cardBorder,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _field(
    DirectoryUiPalette palette, {
    Key? fieldKey,
    required TextEditingController controller,
    required String label,
    IconData? icon,
    String? hint,
    String? helperText,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool enabled = true,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      enabled: enabled,
      onChanged: onChanged,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 14,
        color: palette.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helperText,
        helperMaxLines: 2,
        prefixIcon:
            icon == null ? null : Icon(icon, size: 19, color: palette.primary),
        filled: true,
        fillColor: palette.inputFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.primary, width: 1.6),
        ),
      ),
    );
  }
}

class _LibraryDiscoveryIllustration extends StatelessWidget {
  const _LibraryDiscoveryIllustration({
    required this.primary,
    required this.accent,
  });

  final Color primary;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      height: 68,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(
              Icons.local_library_rounded,
              color: primary,
              size: 32,
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(
                Icons.school_rounded,
                color: Colors.white,
                size: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
