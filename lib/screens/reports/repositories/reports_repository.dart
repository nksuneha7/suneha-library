import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../../models/student_model.dart';
import '../../../services/firestore_service.dart';
import '../models/report_models.dart';
import '../models/report_period.dart';

class ReportsRepository {
  ReportsRepository({FirestoreService? firestoreService})
      : _service = firestoreService ?? FirestoreService.instance;

  final FirestoreService _service;

  Future<ReportsSnapshot> loadReports(ReportDateRange range) async {
    final previousRange = _previousRange(range);
    final today = DateTime.now();
    final todayRange = ReportDateRange(
      start: DateTime(today.year, today.month, today.day),
      end: DateTime(today.year, today.month, today.day),
      period: ReportPeriod.today,
    );

    final currentFeesFuture = _safeLoadMoneyDocs(
      _service.feeTransactionsRef,
      range.start,
      range.exclusiveEnd,
      label: 'current fees',
    );
    final previousFeesFuture = _safeLoadMoneyDocs(
      _service.feeTransactionsRef,
      previousRange.start,
      previousRange.exclusiveEnd,
      label: 'previous fees',
    );
    final currentExpensesFuture = _safeLoadMoneyDocs(
      _service.expensesRef,
      range.start,
      range.exclusiveEnd,
      label: 'current expenses',
    );
    final previousExpensesFuture = _safeLoadMoneyDocs(
      _service.expensesRef,
      previousRange.start,
      previousRange.exclusiveEnd,
      label: 'previous expenses',
    );
    final todayCollectionFuture = _safeLoadMoneyDocs(
      _service.feeTransactionsRef,
      todayRange.start,
      todayRange.exclusiveEnd,
      label: 'today fees',
    );
    final studentsFuture = _loadStudents();

    final currentFees = await currentFeesFuture;
    final previousFees = await previousFeesFuture;
    final currentExpenses = await currentExpensesFuture;
    final previousExpenses = await previousExpensesFuture;
    final todayFees = await todayCollectionFuture;
    final students = await studentsFuture;
    final pendingFee = _sum(students.map((student) => student.pendingFee));
    final activeStudents = students.where((student) => student.isBooked).length;
    final totalCollection = _sum(currentFees.map((doc) => doc.amount));
    final previousCollection = _sum(previousFees.map((doc) => doc.amount));
    final expenseTotal = _sum(currentExpenses.map((doc) => doc.amount));
    final previousExpense = _sum(previousExpenses.map((doc) => doc.amount));
    final netProfit = totalCollection - expenseTotal;
    final previousProfit = previousCollection - previousExpense;
    final todayCollection = _sum(todayFees.map((doc) => doc.amount));
    final yesterdayCollection = await _loadYesterdayCollection(todayRange.start);

    return ReportsSnapshot(
      range: range,
      totalCollection: ReportMetric(
        title: 'Total Collection',
        value: totalCollection,
        isMoney: true,
        trendPercent: _trend(totalCollection, previousCollection),
        trendLabel: 'vs previous ${range.period.label.toLowerCase()}',
      ),
      pendingFee: ReportMetric(
        title: 'Pending Fee',
        value: pendingFee,
        isMoney: true,
        trendPercent: 0,
        trendLabel: 'current pending',
      ),
      todayCollection: ReportMetric(
        title: "Today's Collection",
        value: todayCollection,
        isMoney: true,
        trendPercent: _trend(todayCollection, yesterdayCollection),
        trendLabel: 'vs yesterday',
      ),
      netProfit: ReportMetric(
        title: 'Net Profit',
        value: netProfit,
        isMoney: true,
        trendPercent: _trend(netProfit, previousProfit),
        trendLabel: 'vs previous ${range.period.label.toLowerCase()}',
      ),
      activeStudents: ReportMetric(
        title: 'Active Students',
        value: activeStudents,
        isMoney: false,
        trendPercent: 0,
        trendLabel: 'current active',
      ),
      expenses: ReportMetric(
        title: 'Expenses',
        value: expenseTotal,
        isMoney: true,
        trendPercent: _trend(expenseTotal, previousExpense),
        trendLabel: 'vs previous ${range.period.label.toLowerCase()}',
      ),
      feeTrend: _buildMoneyTrend(currentFees, range),
      incomeExpense: _buildIncomeExpenseTrend(currentFees, currentExpenses, range),
      studentGrowth: _buildStudentGrowth(students, range),
      insights: _buildInsights(
        fees: currentFees,
        students: students,
        totalCollection: totalCollection,
        previousCollection: previousCollection,
      ),
      loadedAt: DateTime.now(),
    );
  }

  Future<void> exportPdf(ReportsSnapshot snapshot) async {
    // The UI owns PDF generation so this repository remains Firestore-only.
  }

  Future<List<_MoneyDoc>> _safeLoadMoneyDocs(
    CollectionReference<Map<String, dynamic>> ref,
    DateTime start,
    DateTime exclusiveEnd, {
    required String label,
  }) async {
    try {
      return await _loadMoneyDocs(ref, start, exclusiveEnd);
    } catch (error, stackTrace) {
      debugPrint('REPORTS_QUERY_ERROR ($label): $error');
      debugPrintStack(stackTrace: stackTrace);
      return const <_MoneyDoc>[];
    }
  }

  Future<List<_MoneyDoc>> _loadMoneyDocs(
    CollectionReference<Map<String, dynamic>> ref,
    DateTime start,
    DateTime exclusiveEnd,
  ) async {
    // Match the working dashboard pattern: one owner-scoped lower-bound query,
    // then apply the exclusive end locally to avoid optional report query failure.
    final snapshot = await ref
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .get();

    return snapshot.docs.map((doc) {
      final data = doc.data();
      final date = _readDate(data['createdAt'] ?? data['paymentDate'] ?? data['date']);
      return _MoneyDoc(
        amount: _money(data['amount'] ?? data['totalApplied'] ?? data['paidAmount']),
        date: date ?? start,
      );
    }).where((doc) {
      return doc.amount > 0 &&
          !doc.date.isBefore(start) &&
          doc.date.isBefore(exclusiveEnd);
    }).toList(growable: false);
  }

  Future<List<StudentModel>> _loadStudents() async {
    try {
      final students = await _service.getStudentsOnce();
      return students.where((student) => student.id.trim().isNotEmpty).toList(growable: false);
    } catch (error, stackTrace) {
      debugPrint('REPORTS_QUERY_ERROR (students): $error');
      debugPrintStack(stackTrace: stackTrace);
      return const <StudentModel>[];
    }
  }

  Future<double> _loadYesterdayCollection(DateTime todayStart) async {
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final yesterdayEnd = todayStart;
    final docs = await _safeLoadMoneyDocs(
      _service.feeTransactionsRef,
      yesterdayStart,
      yesterdayEnd,
      label: 'yesterday fees',
    );
    return _sum(docs.map((doc) => doc.amount));
  }

  ReportDateRange _previousRange(ReportDateRange range) {
    final days = range.exclusiveEnd.difference(range.start).inDays;
    final previousEnd = range.start;
    final previousStart = previousEnd.subtract(Duration(days: math.max(days, 1)));
    return ReportDateRange(
      start: previousStart,
      end: previousEnd.subtract(const Duration(days: 1)),
      period: range.period,
    );
  }

  List<ReportChartPoint> _buildMoneyTrend(
    List<_MoneyDoc> docs,
    ReportDateRange range,
  ) {
    final buckets = _emptyBuckets(range);
    for (final doc in docs) {
      final key = _bucketLabel(doc.date, range);
      buckets[key] = (buckets[key] ?? 0) + doc.amount;
    }
    return buckets.entries
        .map((entry) => ReportChartPoint(label: entry.key, value: entry.value))
        .toList(growable: false);
  }

  List<IncomeExpensePoint> _buildIncomeExpenseTrend(
    List<_MoneyDoc> fees,
    List<_MoneyDoc> expenses,
    ReportDateRange range,
  ) {
    final income = _emptyBuckets(range);
    final expense = _emptyBuckets(range);
    for (final doc in fees) {
      final key = _bucketLabel(doc.date, range);
      income[key] = (income[key] ?? 0) + doc.amount;
    }
    for (final doc in expenses) {
      final key = _bucketLabel(doc.date, range);
      expense[key] = (expense[key] ?? 0) + doc.amount;
    }
    return income.keys
        .map(
          (key) => IncomeExpensePoint(
            label: key,
            income: income[key] ?? 0,
            expense: expense[key] ?? 0,
          ),
        )
        .toList(growable: false);
  }

  List<ReportChartPoint> _buildStudentGrowth(
    List<StudentModel> students,
    ReportDateRange range,
  ) {
    final buckets = _emptyBuckets(range);
    for (final student in students) {
      final date = student.sortTime;
      if (date.isBefore(range.start) || !date.isBefore(range.exclusiveEnd)) {
        continue;
      }
      final key = _bucketLabel(date, range);
      buckets[key] = (buckets[key] ?? 0) + 1;
    }
    return buckets.entries
        .map((entry) => ReportChartPoint(label: entry.key, value: entry.value))
        .toList(growable: false);
  }

  List<ReportInsight> _buildInsights({
    required List<_MoneyDoc> fees,
    required List<StudentModel> students,
    required double totalCollection,
    required double previousCollection,
  }) {
    final byDay = <String, double>{};
    for (final fee in fees) {
      final key = _shortDate(fee.date);
      byDay[key] = (byDay[key] ?? 0) + fee.amount;
    }
    final bestDay = byDay.entries.fold<MapEntry<String, double>?>(
      null,
      (best, item) => best == null || item.value > best.value ? item : best,
    );

    final today = DateTime.now();
    final todayText = _displayDate(today);
    final dueToday = students.where((student) => student.dueDate == todayText).length;

    final roomCounts = <String, int>{};
    for (final student in students.where((student) => student.isBooked)) {
      final room = student.roomName.trim().isEmpty ? 'No room' : student.roomName.trim();
      roomCounts[room] = (roomCounts[room] ?? 0) + 1;
    }
    final bestRoom = roomCounts.entries.fold<MapEntry<String, int>?>(
      null,
      (best, item) => best == null || item.value > best.value ? item : best,
    );

    return [
      ReportInsight(
        title: 'Highest Collection Day',
        value: bestDay == null ? 'No data' : bestDay.key,
        subtitle: bestDay == null ? 'No collection found' : _formatMoney(bestDay.value),
      ),
      ReportInsight(
        title: 'Students Due Today',
        value: '$dueToday Students',
        subtitle: dueToday == 0 ? 'No due today' : 'Needs follow-up',
      ),
      ReportInsight(
        title: 'Best Performing Room',
        value: bestRoom?.key ?? 'No data',
        subtitle: bestRoom == null ? 'No occupied room' : '${bestRoom.value} active students',
      ),
      ReportInsight(
        title: 'Monthly Profit Increase',
        value: '${_trend(totalCollection, previousCollection).toStringAsFixed(0)}%',
        subtitle: 'vs previous period',
      ),
    ];
  }

  Map<String, double> _emptyBuckets(ReportDateRange range) {
    if (range.period == ReportPeriod.year) {
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return {for (final month in months) month: 0};
    }

    final days = range.exclusiveEnd.difference(range.start).inDays;
    if (days <= 1) {
      return {
        'Morning': 0,
        'Afternoon': 0,
        'Evening': 0,
      };
    }

    final bucketCount = math.min(days, 7);
    final step = math.max((days / bucketCount).ceil(), 1);
    final buckets = <String, double>{};
    for (var offset = 0; offset < days; offset += step) {
      final date = range.start.add(Duration(days: offset));
      buckets[_shortDate(date)] = 0;
    }
    return buckets;
  }

  String _bucketLabel(DateTime date, ReportDateRange range) {
    if (range.period == ReportPeriod.year) {
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return months[date.month - 1];
    }
    if (range.exclusiveEnd.difference(range.start).inDays <= 1) {
      if (date.hour < 12) return 'Morning';
      if (date.hour < 17) return 'Afternoon';
      return 'Evening';
    }
    final keys = _emptyBuckets(range).keys.toList();
    if (keys.isEmpty) return _shortDate(date);
    var best = keys.first;
    var bestDiff = 1 << 30;
    for (final key in keys) {
      final bucketDate = _parseShortDate(key, range.start.year);
      final diff = date.difference(bucketDate).inDays.abs();
      if (diff < bestDiff) {
        best = key;
        bestDiff = diff;
      }
    }
    return best;
  }

  DateTime _parseShortDate(String value, int year) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final parts = value.split(' ');
    final day = int.tryParse(parts.first) ?? 1;
    final month = parts.length > 1 ? months.indexOf(parts[1]) + 1 : 1;
    return DateTime(year, month <= 0 ? 1 : month, day);
  }

  double _sum(Iterable<double> values) {
    return values.fold<double>(0, (total, value) => total + value);
  }

  double _trend(double current, double previous) {
    if (previous == 0) return current > 0 ? 100 : 0;
    return ((current - previous) / previous) * 100;
  }

  double _money(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  DateTime? _readDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _shortDate(DateTime date) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${date.day} ${months[date.month - 1]}';
  }

  String _displayDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  String _formatMoney(double value) {
    return 'Rs. ${value.round()}';
  }
}

class _MoneyDoc {
  final double amount;
  final DateTime date;

  const _MoneyDoc({
    required this.amount,
    required this.date,
  });
}
