import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// NotificationService handles in-app local notifications for Suneha Library.
///
/// Designed to be decoupled and non-blocking: any failure (or permission denial)
/// will never crash the app or interrupt core business workflows.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _isInitialized = false;

  // Notification Channel configuration
  static const String channelId = 'suneha_library_alerts';
  static const String channelName = 'Library Alerts & Reminders';
  static const String channelDescription =
      'Notifications for student admission, fee collections, due reminders, and account alerts';

  // Fixed IDs for persistent or updateable notifications
  static const int idAccountCreated = 1001;
  static const int idLogin = 1002;
  static const int idFeeDueSoon = 2001;
  static const int idFeesOverdue = 2002;

  // Debounce tracking for periodic alerts
  DateTime? _lastFeeDueAlertTime;
  int? _lastFeeDueCount;

  DateTime? _lastFeeOverdueAlertTime;
  int? _lastFeeOverdueCount;

  AndroidNotificationDetails get _defaultAndroidDetails =>
      const AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      );

  DarwinNotificationDetails get _defaultDarwinDetails =>
      const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

  NotificationDetails get _defaultNotificationDetails => NotificationDetails(
        android: _defaultAndroidDetails,
        iOS: _defaultDarwinDetails,
      );

  /// Initializes the local notification plugin and configures notification channels.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const DarwinInitializationSettings darwinSettings =
          DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      const InitializationSettings initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          debugPrint('Notification clicked with payload: ${response.payload}');
        },
      );

      if (!kIsWeb && Platform.isAndroid) {
        final androidImplementation = _notificationsPlugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();

        if (androidImplementation != null) {
          await androidImplementation.createNotificationChannel(
            const AndroidNotificationChannel(
              channelId,
              channelName,
              description: channelDescription,
              importance: Importance.high,
            ),
          );
        }
      }

      _isInitialized = true;
      debugPrint('NotificationService initialized successfully.');
    } catch (e, stackTrace) {
      debugPrint('NotificationService initialization failed: $e\n$stackTrace');
    }
  }

  /// Requests notification permission on Android 13+ (API 33+).
  Future<bool> requestPermission() async {
    try {
      if (kIsWeb) return false;

      if (Platform.isAndroid) {
        final androidImplementation = _notificationsPlugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();

        if (androidImplementation != null) {
          final granted =
              await androidImplementation.requestNotificationsPermission();
          return granted ?? false;
        }
      } else if (Platform.isIOS) {
        final iosImplementation = _notificationsPlugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>();

        if (iosImplementation != null) {
          final granted = await iosImplementation.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
          return granted ?? false;
        }
      }
      return true;
    } catch (e) {
      debugPrint('NotificationService requestPermission error: $e');
      return false;
    }
  }

  /// Event 1: New Account Created
  /// Title: Library Ready!
  /// Body: Your library is ready. Start managing your library today.
  Future<void> showAccountCreated() async {
    try {
      await _ensureInitialized();
      await _notificationsPlugin.show(
        idAccountCreated,
        'Library Ready!',
        'Your library is ready. Start managing your library today.',
        _defaultNotificationDetails,
        payload: 'account_created',
      );
    } catch (e) {
      debugPrint('NotificationService showAccountCreated error: $e');
    }
  }

  /// Event 2: User Login
  /// Title: Welcome Back!
  /// Body: You're successfully logged in.
  Future<void> showLoginSuccess() async {
    try {
      await _ensureInitialized();
      await _notificationsPlugin.show(
        idLogin,
        'Welcome Back!',
        "You're successfully logged in.",
        _defaultNotificationDetails,
        payload: 'user_login',
      );
    } catch (e) {
      debugPrint('NotificationService showLoginSuccess error: $e');
    }
  }

  /// Event 3: New Student Admitted
  /// Title: Seat Assigned
  /// Body: [Student Name] has been assigned Seat #[Seat No].
  Future<void> showStudentAdded({
    required String studentName,
    required String seatNo,
  }) async {
    try {
      await _ensureInitialized();
      final int uniqueId = _generateEventNotificationId();
      await _notificationsPlugin.show(
        uniqueId,
        'Seat Assigned',
        '$studentName has been assigned Seat #$seatNo.',
        _defaultNotificationDetails,
        payload: 'student_admitted',
      );
    } catch (e) {
      debugPrint('NotificationService showStudentAdded error: $e');
    }
  }

  /// Event 4: Fee Payment Done
  /// Title: Payment Received
  /// Body: ₹[Amount] received from [Student Name].
  Future<void> showFeeReceived({
    required String amount,
    required String studentName,
  }) async {
    try {
      await _ensureInitialized();
      final int uniqueId = _generateEventNotificationId();
      await _notificationsPlugin.show(
        uniqueId,
        'Payment Received',
        '₹$amount received from $studentName.',
        _defaultNotificationDetails,
        payload: 'fee_received',
      );
    } catch (e) {
      debugPrint('NotificationService showFeeReceived error: $e');
    }
  }

  /// Event 5: Fee Due in 3 Days
  /// Title: Fee Reminder
  /// Body: [Count] students have fees due within 3 days.
  /// Throttled by default so frequent screen visits don't spam the user.
  Future<void> showFeeDueSoon({
    required int count,
    bool force = false,
  }) async {
    if (count <= 0) return;

    final now = DateTime.now();
    if (!force &&
        _lastFeeDueCount == count &&
        _lastFeeDueAlertTime != null &&
        now.difference(_lastFeeDueAlertTime!) < const Duration(hours: 6)) {
      return;
    }

    try {
      await _ensureInitialized();
      await _notificationsPlugin.show(
        idFeeDueSoon,
        'Fee Reminder',
        '$count students have fees due within 3 days.',
        _defaultNotificationDetails,
        payload: 'fee_due_soon',
      );
      _lastFeeDueAlertTime = now;
      _lastFeeDueCount = count;
    } catch (e) {
      debugPrint('NotificationService showFeeDueSoon error: $e');
    }
  }

  /// Event 6: Fee Overdue Alert
  /// Title: Fees Overdue
  /// Body: [Count] students have pending fee payments.
  /// Throttled by default so frequent screen visits don't spam the user.
  Future<void> showFeesOverdue({
    required int count,
    bool force = false,
  }) async {
    if (count <= 0) return;

    final now = DateTime.now();
    if (!force &&
        _lastFeeOverdueCount == count &&
        _lastFeeOverdueAlertTime != null &&
        now.difference(_lastFeeOverdueAlertTime!) < const Duration(hours: 6)) {
      return;
    }

    try {
      await _ensureInitialized();
      await _notificationsPlugin.show(
        idFeesOverdue,
        'Fees Overdue',
        '$count students have pending fee payments.',
        _defaultNotificationDetails,
        payload: 'fees_overdue',
      );
      _lastFeeOverdueAlertTime = now;
      _lastFeeOverdueCount = count;
    } catch (e) {
      debugPrint('NotificationService showFeesOverdue error: $e');
    }
  }

  /// Generates a unique 31-bit positive integer ID for distinct event notifications
  int _generateEventNotificationId() {
    return DateTime.now().millisecondsSinceEpoch.remainder(1000000000) +
        Random().nextInt(1000);
  }

  Future<void> _ensureInitialized() async {
    if (!_isInitialized) {
      await initialize();
    }
  }
}
