import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/friendly_error_message.dart';
import '../services/seat_assignment_service.dart';
import '../services/student_app_directory_service.dart';
import 'add_student_screen.dart';
import 'subscription/subscription_plan_screen.dart';
import 'subscription_access_gate.dart';

/// Responsive, theme-driven screen allowing Library Owners to publish their
/// library to Suneha Student App and process incoming student join requests.
class StudentAppSetupScreen extends StatefulWidget {
  const StudentAppSetupScreen({
    super.key,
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
  });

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

  @override
  State<StudentAppSetupScreen> createState() => _StudentAppSetupScreenState();
}

class _StudentAppSetupScreenState extends State<StudentAppSetupScreen>
    with SingleTickerProviderStateMixin {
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

  late final TabController _tabController;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isDetectingGps = false;
  bool _isBusyRequest = false;
  String? _loadError;

  StudentAppSetupConfig _config = const StudentAppSetupConfig();
  List<OwnerJoinRequestItem> _requests = const <OwnerJoinRequestItem>[];
  String _requestFilter = 'pending';

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _stateController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _timingsController = TextEditingController();
  final TextEditingController _feeController = TextEditingController();
  final TextEditingController _latController = TextEditingController();
  final TextEditingController _lngController = TextEditingController();

  bool _isPublished = false;
  bool _shareShifts = true;
  bool _shareRooms = true;
  bool _acceptingRequests = true;
  bool _showSeatAvailability = true;
  String? _selectedPreviewShiftId;
  String? _selectedPreviewRoomId;
  Set<String> _selectedFacilities = <String>{};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    for (final ctrl in _allControllers) {
      ctrl.addListener(_onPreviewFieldChanged);
    }
    _loadAll();
  }

  List<TextEditingController> get _allControllers => [
        _nameController,
        _descController,
        _addressController,
        _cityController,
        _stateController,
        _pincodeController,
        _phoneController,
        _timingsController,
        _feeController,
        _latController,
        _lngController,
      ];

  void _onPreviewFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final ctrl in _allControllers) {
      ctrl.removeListener(_onPreviewFieldChanged);
      ctrl.dispose();
    }
    _tabController.dispose();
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
    final initLat = _config.lat != null ? _config.lat!.toStringAsFixed(6) : '';
    final initLng = _config.lng != null ? _config.lng!.toStringAsFixed(6) : '';
    final initFee = _config.monthlyFee?.toString() ?? '';
    return _isPublished != _config.isPublished ||
        _shareShifts != _config.shareShifts ||
        _shareRooms != _config.shareRooms ||
        _acceptingRequests != _config.acceptingJoinRequests ||
        _showSeatAvailability != _config.showLiveSeatAvailability ||
        _nameController.text.trim() != _config.name.trim() ||
        _descController.text.trim() != _config.description.trim() ||
        _addressController.text.trim() != _config.address.trim() ||
        _cityController.text.trim() != _config.city.trim() ||
        _stateController.text.trim() != _config.state.trim() ||
        _pincodeController.text.trim() != _config.pincode.trim() ||
        _phoneController.text.trim() != _config.contactPhone.trim() ||
        _timingsController.text.trim() != _config.timings.trim() ||
        _feeController.text.trim() != initFee ||
        _latController.text.trim() != initLat ||
        _lngController.text.trim() != initLng ||
        !setEquals(_selectedFacilities, _config.facilities.toSet());
  }

  void _applySetupToControllers(StudentAppSetupConfig cfg) {
    _config = cfg;
    _isPublished = cfg.isPublished;
    _shareShifts = cfg.shareShifts;
    _shareRooms = cfg.shareRooms;
    _acceptingRequests = cfg.acceptingJoinRequests;
    _showSeatAvailability = cfg.showLiveSeatAvailability;
    _selectedPreviewShiftId = cfg.shiftOptions.any(
      (s) => s.id == _selectedPreviewShiftId,
    )
        ? _selectedPreviewShiftId
        : (cfg.shiftOptions.isNotEmpty ? cfg.shiftOptions.first.id : null);
    _selectedPreviewRoomId = cfg.roomOptions.any(
      (r) => r.id == _selectedPreviewRoomId,
    )
        ? _selectedPreviewRoomId
        : (cfg.roomOptions.isNotEmpty ? cfg.roomOptions.first.id : null);
    _selectedFacilities = Set<String>.from(cfg.facilities);
    _nameController.text = cfg.name;
    _descController.text = cfg.description;
    _addressController.text = cfg.address;
    _cityController.text = cfg.city;
    _stateController.text = cfg.state;
    _pincodeController.text = cfg.pincode;
    _phoneController.text = cfg.contactPhone;
    _timingsController.text = cfg.timings;
    _feeController.text = cfg.monthlyFee?.toString() ?? '';
    _latController.text = cfg.lat != null ? cfg.lat!.toStringAsFixed(6) : '';
    _lngController.text = cfg.lng != null ? cfg.lng!.toStringAsFixed(6) : '';
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final setupFuture = widget.loadSetupFn != null
          ? widget.loadSetupFn!()
          : StudentAppDirectoryService.instance.loadSetup();
      final reqFuture = widget.loadRequestsFn != null
          ? widget.loadRequestsFn!()
          : StudentAppDirectoryService.instance.loadJoinRequests();

      final results = await Future.wait<dynamic>([setupFuture, reqFuture]);
      if (!mounted) return;
      final cfg = results[0] as StudentAppSetupConfig;
      final reqs = results[1] as List<OwnerJoinRequestItem>;
      setState(() {
        _applySetupToControllers(cfg);
        _requests = reqs;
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

  Future<void> _detectCurrentLocation() async {
    if (_isDetectingGps) return;
    setState(() => _isDetectingGps = true);
    try {
      ({double lat, double lng}) coords;
      if (widget.detectLocationFn != null) {
        coords = await widget.detectLocationFn!();
      } else {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Please turn on GPS / Location first.'),
              action: SnackBarAction(
                label: 'Turn On GPS',
                onPressed: () {
                  Geolocator.openLocationSettings();
                },
              ),
            ),
          );
          return;
        }
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) {
          perm = await Geolocator.requestPermission();
        }
        if (perm == LocationPermission.denied ||
            perm == LocationPermission.deniedForever) {
          throw Exception(
            'Location permission is required to detect your library GPS.',
          );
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
        coords = (lat: pos.latitude, lng: pos.longitude);
      }
      if (!mounted) return;
      setState(() {
        _latController.text = coords.lat.toStringAsFixed(6);
        _lngController.text = coords.lng.toStringAsFixed(6);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Library GPS coordinates detected.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(e, fallback: 'Could not detect GPS location.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isDetectingGps = false);
    }
  }

  Future<void> _saveListing() async {
    if (_isSaving) return;

    final name = _nameController.text.trim();
    final city = _cityController.text.trim();
    if (_isPublished && name.length < 2) {
      _showMsg('Enter Library Name before publishing to Student App.');
      return;
    }
    if (_isPublished && city.length < 2) {
      _showMsg('Enter City so nearby students can find your library.');
      return;
    }

    final rawLat = _latController.text.trim();
    final rawLng = _lngController.text.trim();
    double? lat;
    double? lng;
    if (rawLat.isNotEmpty || rawLng.isNotEmpty) {
      lat = double.tryParse(rawLat);
      lng = double.tryParse(rawLng);
      if (lat == null ||
          lng == null ||
          lat < -90 ||
          lat > 90 ||
          lng < -180 ||
          lng > 180) {
        _showMsg('Enter valid Latitude and Longitude coordinates.');
        return;
      }
    }

    final rawFee = _feeController.text.trim();
    final fee = rawFee.isEmpty ? null : int.tryParse(rawFee);
    if (rawFee.isNotEmpty && (fee == null || fee < 0)) {
      _showMsg('Monthly fee must be a valid non-negative number.');
      return;
    }

    final nextCfg = _config.copyWith(
      isPublished: _isPublished,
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
      lat: lat,
      lng: lng,
      clearCoords: lat == null || lng == null,
      facilities: _selectedFacilities.toList(growable: false),
    );

    setState(() => _isSaving = true);
    try {
      final saved = widget.saveListingFn != null
          ? await widget.saveListingFn!(nextCfg)
          : await StudentAppDirectoryService.instance.saveListing(nextCfg);
      if (!mounted) return;
      setState(() {
        _applySetupToControllers(saved);
        _isSaving = false;
      });
      _showMsg(
        saved.isPublished
            ? 'Library details published to Suneha Student App.'
            : 'Student App settings saved (Listing hidden).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showMsg(friendlyErrorMessage(e, fallback: 'Could not save settings.'));
    }
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<String?> _openAdmitForm(OwnerJoinRequestItem req) {
    if (widget.admitNewStudentFn != null) {
      return widget.admitNewStudentFn!(req);
    }
    return Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => AddStudentScreen(
          returnCreatedStudentId: true,
          prefill: StudentAdmissionPrefill(
            studentName: req.studentName,
            phoneNumber: req.studentPhone,
            fatherName: req.fatherName,
            address: req.address,
            gender: req.gender,
            photoUrl: req.studentPhotoUrl,
            preferredShiftId: req.requestedShiftId,
            preferredShiftHint: req.requestedShift,
            preferredRoomId: req.requestedRoomId,
            preferredRoomName: req.requestedRoomName,
            preferredSeatDocId: req.requestedSeatDocId,
            preferredSeatNumber: req.requestedSeatNumber,
          ),
        ),
      ),
    );
  }

  Future<void> _onApproveTap(OwnerJoinRequestItem req) async {
    if (_isBusyRequest) return;
    final palette = _SetupPalette.of(context);
    final hasDirect = req.hasDirectSeatSelection;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: palette.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: palette.softAccentBg,
                    backgroundImage: req.studentPhotoUrl.isNotEmpty
                        ? NetworkImage(req.studentPhotoUrl)
                        : null,
                    child: req.studentPhotoUrl.isEmpty
                        ? Icon(
                            Icons.person_rounded,
                            color: palette.accentIcon,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Admit ${req.studentName}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                            color: palette.textPrimary,
                          ),
                        ),
                        Text(
                          req.studentPhone,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (hasDirect) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.softAccentBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.softAccentBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${req.requestedRoomName.isNotEmpty ? '${req.requestedRoomName} · ' : ''}Seat ${req.requestedSeatNumber}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: palette.accentText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${req.requestedShift}${req.requestedFee != null ? ' · ₹${req.requestedFee}/mo (${req.requestedBillingCycleDays}d)' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: palette.accentIcon,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  key: const ValueKey('one-tap-approve-button'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: palette.successBorder),
                  ),
                  tileColor: palette.successBg,
                  leading: Icon(
                    Icons.verified_rounded,
                    color: palette.successText,
                  ),
                  title: Text(
                    'Approve & Assign Seat Now',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: palette.successText,
                    ),
                  ),
                  subtitle: Text(
                    'Instantly books Seat ${req.requestedSeatNumber} with selected Shift price & photo',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  onTap: () => Navigator.pop(ctx, 'quick'),
                ),
                const SizedBox(height: 10),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  'Assign a seat using your standard Student Admission flow, or link this account to an existing admitted student.',
                  style:
                      TextStyle(fontSize: 12.5, color: palette.textSecondary),
                ),
                const SizedBox(height: 14),
              ],
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: palette.cardBorder),
                ),
                leading: Icon(
                  Icons.person_add_alt_1_rounded,
                  color: palette.accentIcon,
                ),
                title: Text(
                  hasDirect
                      ? 'Edit Details / Collect Cash Fee First'
                      : 'New Admission (Assign Seat & Fee)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Opens Add Student with photo, name, phone, shift & seat pre-filled',
                  style: TextStyle(color: palette.textSecondary),
                ),
                onTap: () => Navigator.pop(ctx, 'new'),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: palette.cardBorder),
                ),
                leading: Icon(
                  Icons.link_rounded,
                  color: palette.infoText,
                ),
                title: Text(
                  'Link Already Admitted Student',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: palette.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Connect an existing library seat record directly',
                  style: TextStyle(color: palette.textSecondary),
                ),
                onTap: () => Navigator.pop(ctx, 'existing'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    if (choice == 'quick') {
      setState(() => _isBusyRequest = true);
      try {
        if (widget.quickApproveRequestFn != null) {
          await widget.quickApproveRequestFn!(req);
        } else {
          await StudentAppDirectoryService.instance
              .admitAndApproveJoinRequest(req);
        }
        if (!mounted) return;
        _showMsg(
          '${req.studentName} approved and assigned Seat ${req.requestedSeatNumber}!',
        );
        await _loadAll();
      } on SeatAssignmentException catch (e) {
        if (!mounted) return;
        setState(() => _isBusyRequest = false);
        _showMsg('${e.message} Opening admission form...');
        final createdId = await _openAdmitForm(req);
        if (!mounted || createdId == null || createdId.trim().isEmpty) return;
        setState(() => _isBusyRequest = true);
        try {
          if (widget.approveRequestFn != null) {
            await widget.approveRequestFn!(req.id, createdId.trim());
          } else {
            await StudentAppDirectoryService.instance.approveJoinRequest(
              requestId: req.id,
              studentId: createdId.trim(),
            );
          }
          if (!mounted) return;
          _showMsg('Student approved and linked to Suneha Student App.');
          await _loadAll();
        } finally {
          if (mounted) setState(() => _isBusyRequest = false);
        }
      } catch (e) {
        if (!mounted) return;
        _showMsg(friendlyErrorMessage(e, fallback: 'Approval failed.'));
      } finally {
        if (mounted) setState(() => _isBusyRequest = false);
      }
      return;
    }

    String? chosenStudentId;
    if (choice == 'new') {
      chosenStudentId = await _openAdmitForm(req);
    } else if (choice == 'existing') {
      chosenStudentId = await _pickExistingStudentId();
    }

    if (!mounted || chosenStudentId == null || chosenStudentId.trim().isEmpty) {
      return;
    }

    setState(() => _isBusyRequest = true);
    try {
      if (widget.approveRequestFn != null) {
        await widget.approveRequestFn!(req.id, chosenStudentId.trim());
      } else {
        await StudentAppDirectoryService.instance.approveJoinRequest(
          requestId: req.id,
          studentId: chosenStudentId.trim(),
        );
      }
      if (!mounted) return;
      _showMsg('Student approved and linked to Suneha Student App.');
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      _showMsg(friendlyErrorMessage(e, fallback: 'Approval failed.'));
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }
  }

  Future<String?> _pickExistingStudentId() async {
    setState(() => _isBusyRequest = true);
    List<LinkableLibraryStudent> students = const <LinkableLibraryStudent>[];
    try {
      students = widget.loadLinkableStudentsFn != null
          ? await widget.loadLinkableStudentsFn!()
          : await StudentAppDirectoryService.instance
              .loadExistingStudentsForLink();
    } catch (e) {
      if (mounted) {
        _showMsg(friendlyErrorMessage(e, fallback: 'Could not load students.'));
      }
      return null;
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }

    if (!mounted) return null;
    if (students.isEmpty) {
      _showMsg('No unlinked active students found. Use New Admission instead.');
      return null;
    }

    final palette = _SetupPalette.of(context);
    String search = '';
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = search.trim().toLowerCase();
          final filtered = students.where((s) {
            if (q.isEmpty) return true;
            return s.studentName.toLowerCase().contains(q) ||
                s.studentCode.toLowerCase().contains(q) ||
                s.seatId.toLowerCase().contains(q) ||
                s.phoneNumber.toLowerCase().contains(q);
          }).toList(growable: false);

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            builder: (_, scrollCtrl) => Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Select Admitted Student',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    onChanged: (v) => setSheetState(() => search = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'Search by name, STD code, or seat',
                      filled: true,
                      fillColor: palette.inputFill,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No matching student found',
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: palette.cardBorder,
                          ),
                          itemBuilder: (_, idx) {
                            final st = filtered[idx];
                            return ListTile(
                              title: Text(
                                st.studentName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: palette.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${st.studentCode} · Seat ${st.seatId.isEmpty ? 'N/A' : st.seatId}${st.roomName.isNotEmpty ? ' (${st.roomName})' : ''}',
                                style: TextStyle(color: palette.textSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => Navigator.pop(ctx, st.id),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _onRejectTap(OwnerJoinRequestItem req) async {
    if (_isBusyRequest) return;
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _RejectReasonDialog(studentName: req.studentName),
    );
    if (note == null || !mounted) return;

    setState(() => _isBusyRequest = true);
    try {
      if (widget.rejectRequestFn != null) {
        await widget.rejectRequestFn!(req.id, note);
      } else {
        await StudentAppDirectoryService.instance.rejectJoinRequest(
          requestId: req.id,
          ownerNote: note,
        );
      }
      if (!mounted) return;
      _showMsg('Join request rejected.');
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      _showMsg(friendlyErrorMessage(e, fallback: 'Reject failed.'));
    } finally {
      if (mounted) setState(() => _isBusyRequest = false);
    }
  }

  void _openPreviewSheet(_SetupPalette palette) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: palette.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              _buildStudentAppPreviewCard(palette, showSectionHeader: true),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _SetupPalette.of(context);
    final isReadOnly = _effectiveReadOnly(context);
    final pendingCount = _requests.where((r) => r.isPending).length;
    final dirty = !isReadOnly && _hasUnsavedChanges;

    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Set Student App',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
            ),
            if (!_isLoading && _loadError == null)
              Text(
                _config.libraryCode.isNotEmpty
                    ? 'Code: ${_config.libraryCode} · ${_isPublished ? 'Published' : 'Hidden'}'
                    : (_isPublished
                        ? 'Published to Student App'
                        : 'Draft / Hidden'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.headerForeground.withValues(alpha: 0.85),
                ),
              ),
          ],
        ),
        foregroundColor: palette.headerForeground,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [palette.brandStart, palette.brandEnd],
            ),
          ),
        ),
        actions: [
          if (!_isLoading &&
              _loadError == null &&
              dirty &&
              MediaQuery.sizeOf(context).width >= 400)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton.icon(
                onPressed: _isSaving ? null : _saveListing,
                style: TextButton.styleFrom(
                  foregroundColor: palette.headerForeground,
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text(
                  'Save',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
            ),
          if (!_isLoading && _loadError == null)
            IconButton(
              tooltip: 'Preview Card',
              onPressed: () => _openPreviewSheet(palette),
              icon: const Icon(Icons.visibility_outlined),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: palette.headerForeground,
          indicatorWeight: 3,
          labelColor: palette.headerForeground,
          unselectedLabelColor:
              palette.headerForeground.withValues(alpha: 0.72),
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
          tabs: [
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.storefront_rounded, size: 18),
                    SizedBox(width: 6),
                    Text('Library Listing'),
                  ],
                ),
              ),
            ),
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.person_add_alt_rounded, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      pendingCount > 0
                          ? 'Join Requests ($pendingCount)'
                          : 'Join Requests',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? _buildErrorView(palette)
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildListingTab(palette, isReadOnly: isReadOnly),
                    _buildRequestsTab(palette, isReadOnly: isReadOnly),
                  ],
                ),
    );
  }

  Widget _buildErrorView(_SetupPalette palette) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _card(
            palette,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: palette.dangerBg,
                  child: Icon(
                    Icons.cloud_off_rounded,
                    color: palette.dangerText,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _loadError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _loadAll,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _isCompact(BuildContext context, double width) {
    return width < 340 || MediaQuery.textScalerOf(context).scale(1) > 1.28;
  }

  Widget _responsivePair({
    required BuildContext context,
    required double availableWidth,
    required Widget first,
    required Widget second,
    double spacing = 10,
    int firstFlex = 1,
    int secondFlex = 1,
  }) {
    if (_isCompact(context, availableWidth)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          SizedBox(height: spacing),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: firstFlex, child: first),
        SizedBox(width: spacing),
        Expanded(flex: secondFlex, child: second),
      ],
    );
  }

  Widget _buildListingTab(_SetupPalette palette, {required bool isReadOnly}) {
    final planMissingFeature = !_config.planIncludesStudentApp;
    final subExpired =
        !_config.subscriptionActive || (widget.isReadOnlyOverride ?? false);
    final dirty = !isReadOnly && _hasUnsavedChanges;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          final horizPad = constraints.maxWidth < 360 ? 12.0 : 16.0;
          final innerMaxWidth = isWide ? 1080.0 : 640.0;
          final fieldWidth = (constraints.maxWidth.clamp(0.0, innerMaxWidth)) -
              (horizPad * 2) -
              32;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: innerMaxWidth),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizPad, 16, horizPad, 32),
                children: [
                  if (planMissingFeature || subExpired) ...[
                    _buildEntitlementBanner(
                      palette,
                      planMissingFeature: planMissingFeature,
                    ),
                    const SizedBox(height: 12),
                  ] else if (_config.effectiveVisibleInStudentApp) ...[
                    _buildLiveStatusBanner(palette),
                    const SizedBox(height: 12),
                  ],
                  if (dirty) ...[
                    _buildUnsavedQuickBar(palette),
                    const SizedBox(height: 12),
                  ],
                  if (isWide) ...[
                    _buildOverviewMetricsStrip(palette),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              _buildVisibilityControlsCard(
                                palette,
                                isReadOnly: isReadOnly,
                              ),
                              const SizedBox(height: 14),
                              _buildFacilitiesCard(
                                palette,
                                isReadOnly: isReadOnly,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              _buildStudentAppPreviewCard(palette),
                              const SizedBox(height: 14),
                              _buildLibraryDetailsCard(
                                context,
                                palette,
                                availableWidth: (innerMaxWidth * 5 / 11) - 48,
                                isReadOnly: isReadOnly,
                              ),
                              const SizedBox(height: 14),
                              _buildGpsLocationCard(
                                context,
                                palette,
                                availableWidth: (innerMaxWidth * 5 / 11) - 48,
                                isReadOnly: isReadOnly,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    _buildVisibilityControlsCard(
                      palette,
                      isReadOnly: isReadOnly,
                    ),
                    const SizedBox(height: 14),
                    _buildOverviewMetricsStrip(palette),
                    const SizedBox(height: 14),
                    _buildLibraryDetailsCard(
                      context,
                      palette,
                      availableWidth: fieldWidth,
                      isReadOnly: isReadOnly,
                    ),
                    const SizedBox(height: 14),
                    _buildGpsLocationCard(
                      context,
                      palette,
                      availableWidth: fieldWidth,
                      isReadOnly: isReadOnly,
                    ),
                    const SizedBox(height: 14),
                    _buildStudentAppPreviewCard(palette),
                    const SizedBox(height: 14),
                    _buildFacilitiesCard(palette, isReadOnly: isReadOnly),
                  ],
                  const SizedBox(height: 18),
                  _buildPrimarySaveButton(palette, isReadOnly: isReadOnly),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLiveStatusBanner(_SetupPalette palette) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.successBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.successBorder),
      ),
      child: Row(
        children: [
          Icon(
            Icons.verified_rounded,
            color: palette.successText,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Live in Student App Search (${_config.planName.isEmpty ? 'Active Plan' : _config.planName}) — Students nearby can discover your library.',
              style: TextStyle(
                color: palette.successText,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewMetricsStrip(_SetupPalette palette) {
    final pendingCount = _requests.where((r) => r.isPending).length;
    return _card(
      palette,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _metricPill(
            palette,
            icon: Icons.event_seat_rounded,
            label: '${_config.availableSeats}/${_config.totalSeats} Seats Free',
            color: palette.successText,
            bgColor: palette.successBg,
          ),
          _metricPill(
            palette,
            icon: Icons.schedule_rounded,
            label: '${_config.shiftOptions.length} Shifts',
            color: palette.accentIcon,
            bgColor: palette.softAccentBg,
          ),
          _metricPill(
            palette,
            icon: Icons.meeting_room_outlined,
            label: '${_config.roomOptions.length} Rooms',
            color: palette.accentIcon,
            bgColor: palette.softAccentBg,
          ),
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _tabController.animateTo(1),
            child: _metricPill(
              palette,
              icon: Icons.person_add_alt_1_rounded,
              label: '$pendingCount Pending',
              color: pendingCount > 0
                  ? palette.warningText
                  : palette.textSecondary,
              bgColor: pendingCount > 0 ? palette.warningBg : palette.inputFill,
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricPill(
    _SetupPalette palette, {
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14.5, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnsavedQuickBar(_SetupPalette palette) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: palette.warningBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.warningBorder),
      ),
      child: Row(
        children: [
          Icon(Icons.edit_note_rounded, color: palette.warningText, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'You have unsaved changes',
              style: TextStyle(
                color: palette.warningText,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
          FilledButton(
            onPressed: _isSaving ? null : _saveListing,
            style: FilledButton.styleFrom(
              backgroundColor: palette.primary,
              foregroundColor: palette.onPrimary,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text(
              'Save Now',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisibilityControlsCard(
    _SetupPalette palette, {
    required bool isReadOnly,
  }) {
    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            palette,
            icon: Icons.tune_rounded,
            title: 'Visibility & Admission Controls',
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _isPublished,
            onChanged:
                isReadOnly ? null : (v) => setState(() => _isPublished = v),
            title: Text(
              'Show My Library in Student App',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              'Students nearby can discover your library by location',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('toggle-share-shifts'),
            contentPadding: EdgeInsets.zero,
            value: _shareShifts,
            onChanged:
                isReadOnly ? null : (v) => setState(() => _shareShifts = v),
            title: Text(
              'Set Shift (Show Shifts & Prices)',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              'Auto-loads your Shifts and exact monthly fee for Student App',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
          if (_shareShifts) _buildOwnerShiftDropdown(palette),
          SwitchListTile.adaptive(
            key: const ValueKey('toggle-share-rooms'),
            contentPadding: EdgeInsets.zero,
            value: _shareRooms,
            onChanged:
                isReadOnly ? null : (v) => setState(() => _shareRooms = v),
            title: Text(
              'Set Room (Show Rooms & Vacant Seats)',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              'Auto-loads your Rooms and vacant seats for Student selection',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
          if (_shareRooms) _buildOwnerRoomDropdown(palette),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _acceptingRequests,
            onChanged: (isReadOnly || !_isPublished)
                ? null
                : (v) => setState(() => _acceptingRequests = v),
            title: Text(
              'Accept Online Join Requests',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              'Verified Student App users can request admission',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _showSeatAvailability,
            onChanged: isReadOnly
                ? null
                : (v) => setState(() => _showSeatAvailability = v),
            title: Text(
              'Show Live Vacant Seats Count',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: palette.textPrimary,
              ),
            ),
            subtitle: Text(
              'Currently ${_config.availableSeats} / ${_config.totalSeats} seats vacant',
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryDetailsCard(
    BuildContext context,
    _SetupPalette palette, {
    required double availableWidth,
    required bool isReadOnly,
  }) {
    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            palette,
            icon: Icons.storefront_outlined,
            title: 'Library Details Shown to Students',
          ),
          const SizedBox(height: 12),
          _field(
            palette,
            controller: _nameController,
            label: 'Library Name *',
            enabled: !isReadOnly,
          ),
          const SizedBox(height: 12),
          _field(
            palette,
            controller: _descController,
            label: 'About / Highlights',
            maxLines: 2,
            enabled: !isReadOnly,
          ),
          const SizedBox(height: 12),
          _field(
            palette,
            controller: _addressController,
            label: 'Street Address / Landmark',
            enabled: !isReadOnly,
          ),
          const SizedBox(height: 12),
          _responsivePair(
            context: context,
            availableWidth: availableWidth,
            first: _field(
              palette,
              controller: _cityController,
              label: 'City / Town *',
              enabled: !isReadOnly,
            ),
            second: _field(
              palette,
              controller: _pincodeController,
              label: 'PIN Code',
              keyboardType: TextInputType.number,
              enabled: !isReadOnly,
            ),
          ),
          const SizedBox(height: 12),
          _responsivePair(
            context: context,
            availableWidth: availableWidth,
            first: _field(
              palette,
              controller: _stateController,
              label: 'State',
              enabled: !isReadOnly,
            ),
            second: _field(
              palette,
              controller: _phoneController,
              label: 'Inquiry Phone',
              keyboardType: TextInputType.phone,
              enabled: !isReadOnly,
            ),
          ),
          const SizedBox(height: 12),
          _responsivePair(
            context: context,
            availableWidth: availableWidth,
            firstFlex: 3,
            secondFlex: 2,
            first: _field(
              palette,
              controller: _timingsController,
              label: 'Opening Hours',
              enabled: !isReadOnly,
            ),
            second: _field(
              palette,
              controller: _feeController,
              label: 'Starting Fee (₹/mo)',
              keyboardType: TextInputType.number,
              enabled: !isReadOnly,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGpsLocationCard(
    BuildContext context,
    _SetupPalette palette, {
    required double availableWidth,
    required bool isReadOnly,
  }) {
    final hasGps = double.tryParse(_latController.text.trim()) != null &&
        double.tryParse(_lngController.text.trim()) != null;

    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 19,
                color: hasGps ? palette.successText : palette.accentIcon,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'GPS Location (For Nearby Search)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: (isReadOnly || _isDetectingGps)
                    ? null
                    : _detectCurrentLocation,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: palette.primary,
                ),
                icon: _isDetectingGps
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded, size: 17),
                label: Text(_isDetectingGps ? 'Detecting...' : 'Detect GPS'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _responsivePair(
            context: context,
            availableWidth: availableWidth,
            first: _field(
              palette,
              controller: _latController,
              label: 'Latitude',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              enabled: !isReadOnly,
            ),
            second: _field(
              palette,
              controller: _lngController,
              label: 'Longitude',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              enabled: !isReadOnly,
            ),
          ),
          if (!hasGps) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.warningBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.warningBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: palette.warningText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Stand at your library and tap Detect GPS so students turning on Location find you first.',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.warningText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFacilitiesCard(
    _SetupPalette palette, {
    required bool isReadOnly,
  }) {
    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            palette,
            icon: Icons.verified_user_outlined,
            title: 'Facilities',
            trailing: Text(
              '${_selectedFacilities.length} selected',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: palette.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: StudentAppSetupConfig.facilityCatalog.map((facility) {
              final selected = _selectedFacilities.contains(facility);
              final icon = _facilityIcons[facility] ??
                  Icons.check_circle_outline_rounded;
              return FilterChip(
                avatar: Icon(
                  icon,
                  size: 16,
                  color: selected ? palette.primary : palette.textSecondary,
                ),
                label: Text(facility),
                selected: selected,
                selectedColor: palette.softAccentBg,
                checkmarkColor: palette.primary,
                side: BorderSide(
                  color: selected ? palette.primary : palette.cardBorder,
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
                      },
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimarySaveButton(
    _SetupPalette palette, {
    required bool isReadOnly,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        key: const ValueKey('save-student-app-listing-button'),
        onPressed: (isReadOnly || _isSaving) ? null : _saveListing,
        icon: _isSaving
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.onPrimary,
                ),
              )
            : const Icon(Icons.publish_rounded),
        label: Text(
          _isSaving
              ? 'Saving...'
              : (_isPublished
                  ? 'Save & Publish to Student App'
                  : 'Save Settings'),
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: palette.primary,
          foregroundColor: palette.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  Widget _buildRequestsTab(_SetupPalette palette, {required bool isReadOnly}) {
    final pendingCount = _requests.where((r) => r.isPending).length;
    final approvedCount = _requests.where((r) => r.isApproved).length;
    final rejectedCount = _requests.where((r) => r.isRejected).length;

    final countFor = <String, int>{
      'pending': pendingCount,
      'approved': approvedCount,
      'rejected': rejectedCount,
      'all': _requests.length,
    };

    final filtered = _requests.where((r) {
      if (_requestFilter == 'all') return true;
      return r.status.toLowerCase() == _requestFilter;
    }).toList(growable: false);

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final horizPad = constraints.maxWidth < 360 ? 12.0 : 16.0;
          final maxWidth = isWide ? 1080.0 : 640.0;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizPad, 14, horizPad, 32),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children:
                          ['pending', 'approved', 'rejected', 'all'].map((key) {
                        final selected = _requestFilter == key;
                        final count = countFor[key] ?? 0;
                        final label =
                            '${key[0].toUpperCase()}${key.substring(1)}${count > 0 ? ' ($count)' : ''}';
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(label),
                            selected: selected,
                            selectedColor: palette.softAccentBg,
                            onSelected: (_) =>
                                setState(() => _requestFilter = key),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (filtered.isEmpty)
                    _card(
                      palette,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Column(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor: palette.softAccentBg,
                              child: Icon(
                                Icons.inbox_rounded,
                                size: 30,
                                color: palette.accentIcon,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No $_requestFilter join requests',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'When students request to join from Suneha Student App, they will appear here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: palette.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (isWide)
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: filtered.map((req) {
                        final cardWidth =
                            (constraints.maxWidth.clamp(0.0, maxWidth) -
                                    (horizPad * 2) -
                                    14) /
                                2;
                        return SizedBox(
                          width: cardWidth,
                          child: _buildRequestCard(
                            context,
                            palette,
                            req,
                            cardWidth: cardWidth,
                            isReadOnly: isReadOnly,
                          ),
                        );
                      }).toList(growable: false),
                    )
                  else
                    ...filtered.map(
                      (req) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildRequestCard(
                          context,
                          palette,
                          req,
                          cardWidth: constraints.maxWidth - (horizPad * 2) - 32,
                          isReadOnly: isReadOnly,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showStudentPhotoPreview(
    _SetupPalette palette,
    OwnerJoinRequestItem req,
  ) {
    if (req.studentPhotoUrl.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: palette.cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        req.studentName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15.5,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: InteractiveViewer(
                    child: Image.network(
                      req.studentPhotoUrl,
                      height: 300,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Padding(
                        padding: EdgeInsets.all(24),
                        child: Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRequestCard(
    BuildContext context,
    _SetupPalette palette,
    OwnerJoinRequestItem req, {
    required double cardWidth,
    required bool isReadOnly,
  }) {
    final statusColor = req.isApproved
        ? palette.successText
        : req.isRejected
            ? palette.dangerText
            : palette.warningText;
    final statusBg = req.isApproved
        ? palette.successBg
        : req.isRejected
            ? palette.dangerBg
            : palette.warningBg;

    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: req.studentPhotoUrl.isNotEmpty
                    ? () => _showStudentPhotoPreview(palette, req)
                    : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: palette.softAccentBg,
                      backgroundImage: req.studentPhotoUrl.isNotEmpty
                          ? NetworkImage(req.studentPhotoUrl)
                          : null,
                      child: req.studentPhotoUrl.isEmpty
                          ? Icon(
                              Icons.person_rounded,
                              color: palette.accentIcon,
                            )
                          : null,
                    ),
                    if (req.studentPhotoUrl.isNotEmpty)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            color: palette.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: palette.cardBg,
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            Icons.zoom_in_rounded,
                            size: 11,
                            color: palette.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      req.studentName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: palette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'App ID: ${req.globalStudentCode.isEmpty ? 'Student' : req.globalStudentCode} · ${req.studentPhone}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  req.status.toUpperCase(),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          if (req.studentEmail.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              req.studentEmail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ],
          if (req.fatherName.isNotEmpty || req.address.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (req.fatherName.isNotEmpty) 'S/o ${req.fatherName}',
                if (req.gender.isNotEmpty) req.gender,
                if (req.address.isNotEmpty) req.address,
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: palette.softAccentBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.softAccentBorder),
                ),
                child: Text(
                  'Shift: ${req.requestedShift}${req.requestedFee != null ? ' · ₹${req.requestedFee}/mo' : ''}',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.accentText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (req.requestedSeatNumber.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.successBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.successBorder),
                  ),
                  child: Text(
                    '${req.requestedRoomName.isNotEmpty ? '${req.requestedRoomName} · ' : ''}Seat ${req.requestedSeatNumber}',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.successText,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          if (req.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Note: ${req.notes}',
              style: TextStyle(fontSize: 12, color: palette.textPrimary),
            ),
          ],
          if (req.isApproved && req.assignedStudentCode.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Admitted: ${req.assignedStudentCode}${req.assignedSeatNumber.isNotEmpty ? ' · Seat ${req.assignedSeatNumber}' : ''}',
              style: TextStyle(
                color: palette.successText,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ],
          if (req.isRejected && req.ownerNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Reason: ${req.ownerNote}',
              style: TextStyle(
                color: palette.dangerText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (req.isPending && !isReadOnly) ...[
            const SizedBox(height: 12),
            _responsivePair(
              context: context,
              availableWidth: cardWidth,
              firstFlex: 1,
              secondFlex: 2,
              first: SizedBox(
                height: 44,
                child: OutlinedButton(
                  onPressed: _isBusyRequest ? null : () => _onRejectTap(req),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.dangerText,
                    side: BorderSide(color: palette.dangerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Reject'),
                ),
              ),
              second: SizedBox(
                height: 44,
                child: FilledButton.icon(
                  key: ValueKey('approve-request-${req.id}'),
                  onPressed: _isBusyRequest ? null : () => _onApproveTap(req),
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    req.hasDirectSeatSelection
                        ? 'Approve (${req.requestedSeatNumber})'
                        : 'Approve & Admit',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xff16a34a),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOwnerShiftDropdown(_SetupPalette palette) {
    final shifts = _config.shiftOptions;
    if (shifts.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.warningBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.warningBorder),
        ),
        child: Text(
          'No shifts found yet. Add shifts in Dashboard → Shifts first so they appear automatically here.',
          style: TextStyle(
            fontSize: 12,
            color: palette.warningText,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    final currentVal = shifts.any((s) => s.id == _selectedPreviewShiftId)
        ? _selectedPreviewShiftId
        : shifts.first.id;
    final selectedShift = shifts.firstWhere(
      (s) => s.id == currentVal,
      orElse: () => shifts.first,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.softAccentBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.softAccentBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('owner-shifts-dropdown'),
            initialValue: currentVal,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Added Shifts Shown in Student App (${shifts.length})',
              filled: true,
              fillColor: palette.cardBg,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            items: shifts.map((s) {
              final feeTxt =
                  s.monthlyFee != null ? ' · ₹${s.monthlyFee}/mo' : '';
              final timingTxt = s.timings.isNotEmpty ? ' (${s.timings})' : '';
              return DropdownMenuItem<String>(
                value: s.id,
                child: Text(
                  '${s.shiftName}$timingTxt$feeTxt',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              );
            }).toList(growable: false),
            onChanged: (v) => setState(() => _selectedPreviewShiftId = v),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: shifts.map((s) {
                final selected = s.id == currentVal;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _selectedPreviewShiftId = s.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? palette.primary : palette.cardBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              selected ? palette.primary : palette.cardBorder,
                        ),
                      ),
                      child: Text(
                        '${s.shiftName}${s.monthlyFee != null ? ' · ₹${s.monthlyFee}' : ''}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? palette.onPrimary
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            selectedShift.monthlyFee != null
                ? 'Selected Shift Price: ₹${selectedShift.monthlyFee} / ${selectedShift.billingCycleDays} days'
                : 'Cycle: ${selectedShift.billingCycleDays} days (configure shift monthly fee in Shifts)',
            style: TextStyle(
              fontSize: 11.5,
              color: palette.accentText,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerRoomDropdown(_SetupPalette palette) {
    final rooms = _config.roomOptions;
    if (rooms.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: palette.warningBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.warningBorder),
        ),
        child: Text(
          'No rooms found yet. Add rooms & seats from Dashboard → Seats first.',
          style: TextStyle(
            fontSize: 12,
            color: palette.warningText,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    final currentVal = rooms.any((r) => r.id == _selectedPreviewRoomId)
        ? _selectedPreviewRoomId
        : rooms.first.id;
    final selectedRoom = rooms.firstWhere(
      (r) => r.id == currentVal,
      orElse: () => rooms.first,
    );
    final vacantForSelectedShift =
        selectedRoom.vacantForShift(_selectedPreviewShiftId);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.softAccentBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.softAccentBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('owner-rooms-dropdown'),
            initialValue: currentVal,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Added Rooms & Free Seats (${rooms.length})',
              filled: true,
              fillColor: palette.cardBg,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            items: rooms.map((r) {
              final freeCount = r.vacantForShift(_selectedPreviewShiftId);
              final codeTxt = r.roomCode.isNotEmpty ? ' (${r.roomCode})' : '';
              return DropdownMenuItem<String>(
                value: r.id,
                child: Text(
                  '${r.roomName}$codeTxt · $freeCount / ${r.totalSeats} free',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              );
            }).toList(growable: false),
            onChanged: (v) => setState(() => _selectedPreviewRoomId = v),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: rooms.map((r) {
                final freeCount = r.vacantForShift(_selectedPreviewShiftId);
                final selected = r.id == currentVal;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _selectedPreviewRoomId = r.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? palette.primary : palette.cardBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              selected ? palette.primary : palette.cardBorder,
                        ),
                      ),
                      child: Text(
                        '${r.roomName} · $freeCount/${r.totalSeats} free',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: selected
                              ? palette.onPrimary
                              : palette.textPrimary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$vacantForSelectedShift vacant seat(s) in ${selectedRoom.roomName} available for students to select',
            style: TextStyle(
              fontSize: 11.5,
              color: palette.accentText,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntitlementBanner(
    _SetupPalette palette, {
    required bool planMissingFeature,
  }) {
    final planLabel =
        _config.planName.isEmpty ? 'current plan' : _config.planName;
    final title = planMissingFeature
        ? 'Plan Upgrade Required for Student App'
        : 'Subscription Expired — Listing Auto-Hidden';
    final subtitle = planMissingFeature
        ? 'Suneha Student App listing is not included in $planLabel. Upgrade to a plan with Student App access. All your library details stay safe.'
        : 'Your library is temporarily hidden from Student App search. All your details are safely saved and will automatically reappear as soon as you renew.';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: planMissingFeature ? palette.softAccentBg : palette.warningBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: planMissingFeature
              ? palette.softAccentBorder
              : palette.warningBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                planMissingFeature
                    ? Icons.workspace_premium_rounded
                    : Icons.lock_clock_rounded,
                color: planMissingFeature
                    ? palette.accentIcon
                    : palette.warningText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                        color: planMissingFeature
                            ? palette.accentText
                            : palette.warningText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: planMissingFeature
                            ? palette.accentText
                            : palette.warningText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SubscriptionPlanScreen(),
                  ),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor:
                    planMissingFeature ? palette.primary : palette.warningText,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.upgrade_rounded, size: 17),
              label: Text(planMissingFeature ? 'View Plans' : 'Renew Plan'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentAppPreviewCard(
    _SetupPalette palette, {
    bool showSectionHeader = false,
  }) {
    final name = _nameController.text.trim().isEmpty
        ? 'Your Library Name'
        : _nameController.text.trim();
    final locationParts = [
      if (_addressController.text.trim().isNotEmpty)
        _addressController.text.trim(),
      if (_cityController.text.trim().isNotEmpty) _cityController.text.trim(),
      if (_pincodeController.text.trim().isNotEmpty)
        _pincodeController.text.trim(),
    ].join(', ');
    final fee = int.tryParse(_feeController.text.trim());
    final hasGps = double.tryParse(_latController.text.trim()) != null &&
        double.tryParse(_lngController.text.trim()) != null;
    final canAppear = _isPublished &&
        _config.subscriptionActive &&
        _config.planIncludesStudentApp;

    return _card(
      palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.visibility_rounded,
                size: 18,
                color: palette.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  showSectionHeader
                      ? 'Live Student App Preview'
                      : 'Preview in Suneha Student App',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: palette.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: canAppear ? palette.successBg : palette.inputFill,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  canAppear ? 'VISIBLE' : 'HIDDEN',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color:
                        canAppear ? palette.successText : palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.inputFill,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15.5,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: hasGps ? palette.infoBg : palette.warningBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        hasGps ? 'GPS Ready' : 'No GPS',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color:
                              hasGps ? palette.infoText : palette.warningText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 14,
                      color: palette.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        locationParts.isEmpty
                            ? 'Add address, city & PIN above'
                            : locationParts,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (_showSeatAvailability)
                      Chip(
                        label: Text(
                          '${_config.availableSeats} seats free',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (_shareShifts && _config.shiftOptions.isNotEmpty)
                      Chip(
                        label: Text(
                          '${_config.shiftOptions.length} Shifts',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (_shareRooms && _config.roomOptions.isNotEmpty)
                      Chip(
                        label: Text(
                          '${_config.roomOptions.length} Rooms',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ..._selectedFacilities.take(3).map(
                          (f) => Chip(
                            avatar: Icon(
                              _facilityIcons[f] ??
                                  Icons.check_circle_outline_rounded,
                              size: 14,
                            ),
                            label: Text(
                              f,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  fee == null
                      ? 'Fee: Contact owner · ${_timingsController.text.trim()}'
                      : '₹$fee / month · ${_timingsController.text.trim()}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: palette.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(
    _SetupPalette palette, {
    required IconData icon,
    required String title,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Icon(icon, size: 19, color: palette.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              color: palette.textPrimary,
            ),
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _card(
    _SetupPalette palette, {
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.cardBorder),
        boxShadow: palette.isDark
            ? null
            : [
                BoxShadow(
                  color: palette.primary.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: child,
    );
  }

  Widget _field(
    _SetupPalette palette, {
    required TextEditingController controller,
    required String label,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: keyboardType,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: palette.inputFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.cardBorder),
        ),
        isDense: true,
      ),
    );
  }
}

class _SetupPalette {
  const _SetupPalette({
    required this.isDark,
    required this.primary,
    required this.onPrimary,
    required this.brandStart,
    required this.brandEnd,
    required this.headerForeground,
    required this.pageBg,
    required this.cardBg,
    required this.cardBorder,
    required this.inputFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.softAccentBg,
    required this.softAccentBorder,
    required this.accentText,
    required this.accentIcon,
    required this.successBg,
    required this.successBorder,
    required this.successText,
    required this.warningBg,
    required this.warningBorder,
    required this.warningText,
    required this.dangerBg,
    required this.dangerBorder,
    required this.dangerText,
    required this.infoBg,
    required this.infoText,
  });

  final bool isDark;
  final Color primary;
  final Color onPrimary;
  final Color brandStart;
  final Color brandEnd;
  final Color headerForeground;
  final Color pageBg;
  final Color cardBg;
  final Color cardBorder;
  final Color inputFill;
  final Color textPrimary;
  final Color textSecondary;
  final Color softAccentBg;
  final Color softAccentBorder;
  final Color accentText;
  final Color accentIcon;
  final Color successBg;
  final Color successBorder;
  final Color successText;
  final Color warningBg;
  final Color warningBorder;
  final Color warningText;
  final Color dangerBg;
  final Color dangerBorder;
  final Color dangerText;
  final Color infoBg;
  final Color infoText;

  factory _SetupPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final primary = cs.primary;
    final darkVioletStart = Color.lerp(primary, Colors.black, 0.28) ?? primary;

    return _SetupPalette(
      isDark: isDark,
      primary: primary,
      onPrimary: cs.onPrimary,
      brandStart: isDark ? darkVioletStart : const Color(0xff4c1d95),
      brandEnd: isDark ? primary : const Color(0xff6d28d9),
      headerForeground: Colors.white,
      pageBg: theme.scaffoldBackgroundColor,
      cardBg: isDark ? cs.surfaceContainerLow : cs.surface,
      cardBorder: cs.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.7),
      inputFill: isDark
          ? cs.surfaceContainerHighest.withValues(alpha: 0.45)
          : cs.surfaceContainerLowest,
      textPrimary: cs.onSurface,
      textSecondary: cs.onSurfaceVariant,
      softAccentBg: isDark
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : cs.primaryContainer.withValues(alpha: 0.45),
      softAccentBorder: primary.withValues(alpha: isDark ? 0.45 : 0.25),
      accentText: isDark ? cs.primaryContainer : cs.onPrimaryContainer,
      accentIcon: isDark ? cs.primary : primary,
      successBg: isDark ? const Color(0xff052e16) : const Color(0xffecfdf5),
      successBorder: isDark ? const Color(0xff166534) : const Color(0xffa7f3d0),
      successText: isDark ? const Color(0xff4ade80) : const Color(0xff065f46),
      warningBg: isDark ? const Color(0xff451a03) : const Color(0xfffffbeb),
      warningBorder: isDark ? const Color(0xff92400e) : const Color(0xfffde68a),
      warningText: isDark ? const Color(0xfffbbf24) : const Color(0xffb45309),
      dangerBg: isDark ? const Color(0xff450a0a) : const Color(0xfffef2f2),
      dangerBorder: isDark ? const Color(0xff991b1b) : const Color(0xfffca5a5),
      dangerText: isDark ? const Color(0xfff87171) : const Color(0xffdc2626),
      infoBg: isDark ? const Color(0xff0c4a6e) : const Color(0xffe0f2fe),
      infoText: isDark ? const Color(0xff38bdf8) : const Color(0xff0369a1),
    );
  }
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog({required this.studentName});

  final String studentName;

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  static const List<String> _quickReasons = <String>[
    'Selected shift seats are full right now',
    'Please call library before admission',
    'ID proof verification required first',
  ];

  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _SetupPalette.of(context);
    return AlertDialog(
      backgroundColor: palette.cardBg,
      title: Text('Reject ${widget.studentName}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickReasons.map((reason) {
                return ActionChip(
                  label: Text(
                    reason,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () {
                    setState(() {
                      _noteCtrl.text = reason;
                    });
                  },
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLength: 200,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Optional reason for student',
                hintText: 'e.g. Selected shift seats are full right now',
                filled: true,
                fillColor: palette.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: palette.dangerText,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(context, _noteCtrl.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}
