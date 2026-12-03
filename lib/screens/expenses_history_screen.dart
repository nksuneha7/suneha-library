import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:permission_handler/permission_handler.dart';

import '../services/firestore_service.dart';
import '../services/friendly_error_message.dart';
import '../services/library_branding_service.dart';

class ExpensesHistoryScreen extends StatefulWidget {
  const ExpensesHistoryScreen({super.key});

  static Future<Uint8List> buildExpenseReportPdf({
    required String libraryName,
    required String filterLabel,
    required String fromDateText,
    required String toDateText,
    required int totalRecords,
    required double totalAmount,
    required List<List<String>> tableRows,
  }) async {
    final resolvedLibraryName = LibraryBrandingService.resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: libraryName,
      fallbackLibraryName: 'Library',
    );
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        footer: (context) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                LibraryBrandingService.poweredByFooter,
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColors.grey600,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          pw.Center(
            child: pw.Text(
              resolvedLibraryName.toUpperCase(),
              style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Center(child: pw.Text('Expenses History Report')),
          pw.SizedBox(height: 18),
          pw.Text('Filter: $filterLabel'),
          pw.Text('From: $fromDateText'),
          pw.Text('To: $toDateText'),
          pw.Text('Total Records: $totalRecords'),
          pw.Text('Total Expense: Rs ${totalAmount.toStringAsFixed(0)}'),
          pw.SizedBox(height: 18),
          pw.TableHelper.fromTextArray(
            headers: const ['No.', 'Title', 'Amount', 'Date', 'Time'],
            data: tableRows,
          ),
        ],
      ),
    );

    return pdf.save();
  }

  @override
  State<ExpensesHistoryScreen> createState() => _ExpensesHistoryScreenState();
}

class _ExpensesHistoryScreenState extends State<ExpensesHistoryScreen> {
  static const int _pageSize = 25;

  bool isSavingPdf = false;
  String selectedFilter = 'Monthly';
  String searchText = '';
  bool recentFirst = true;
  DateTimeRange? customRange;
  final List<Map<String, dynamic>> _expenses = [];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadExpenses(refresh: true);
  }

  Future<void> _loadExpenses({bool refresh = false}) async {
    if (_isLoadingMore) return;

    setState(() {
      if (refresh) {
        _isLoading = true;
        _errorMessage = null;
        _hasMore = true;
        _lastDocument = null;
      } else {
        _isLoadingMore = true;
      }
    });

    try {
      final page = await FirestoreService.instance.getExpenseHistoryPage(
        limit: _pageSize,
        startAfter: refresh ? null : _lastDocument,
      );

      if (!mounted) return;
      setState(() {
        if (refresh) {
          _expenses
            ..clear()
            ..addAll(page.items);
        } else {
          final existingIds = _expenses.map((item) => item['id']).toSet();
          _expenses.addAll(
            page.items.where((item) => !existingIds.contains(item['id'])),
          );
        }
        _lastDocument = page.lastDocument;
        _hasMore = page.hasMore;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Expenses could not be loaded.';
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

  DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    try {
      if (raw is Timestamp) return raw.toDate();
      if (raw is DateTime) return raw;
      return DateTime.tryParse(raw.toString());
    } catch (_) {
      return null;
    }
  }

  String _monthName(int month) {
    const names = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return names[month - 1];
  }

  String _formatDate(dynamic raw) {
    final date = _parseDate(raw);
    if (date == null) return '-';
    return '${date.day.toString().padLeft(2, '0')} ${_monthName(date.month)} ${date.year}';
  }

  String _formatTime(dynamic raw) {
    final date = _parseDate(raw);
    if (date == null) return '-';
    int hour = date.hour;
    final minute = date.minute.toString().padLeft(2, '0');
    final ampm = hour >= 12 ? 'PM' : 'AM';
    hour = hour % 12;
    if (hour == 0) hour = 12;
    return '${hour.toString().padLeft(2, '0')}:$minute $ampm';
  }

  DateTimeRange _rangeForFilter() {
    if (customRange != null) return customRange!;

    final now = DateTime.now();

    if (selectedFilter == 'Daily') {
      final start = DateTime(now.year, now.month, now.day);
      return DateTimeRange(start: start, end: start);
    }

    if (selectedFilter == 'Weekly') {
      final start = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      return DateTimeRange(start: start, end: start.add(const Duration(days: 6)));
    }

    if (selectedFilter == 'Yearly') {
      return DateTimeRange(
        start: DateTime(now.year, 1, 1),
        end: DateTime(now.year, 12, 31),
      );
    }

    return DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month + 1, 0),
    );
  }

  Future<void> _pickDateRange() async {
    final range = _rangeForFilter();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: range,
      helpText: 'Select From Date - To Date',
    );

    if (picked != null) {
      setState(() {
        customRange = picked;
        selectedFilter = 'Custom';
      });
    }
  }

  List<Map<String, dynamic>> _applyFilter(List<Map<String, dynamic>> items) {
    final range = _rangeForFilter();

    final filtered = items.where((item) {
      final rawDate = item['createdAt'] ?? item['date'] ?? item['paymentDate'];
      final date = _parseDate(rawDate);

      final title = (item['title'] ?? item['name'] ?? 'Expense')
          .toString()
          .toLowerCase();

      if (searchText.trim().isNotEmpty &&
          !title.contains(searchText.trim().toLowerCase())) {
        return false;
      }

      if (date == null) return true;

      final start = DateTime(range.start.year, range.start.month, range.start.day);
      final end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59);

      return !date.isBefore(start) && !date.isAfter(end);
    }).toList();

    filtered.sort((a, b) {
      final da = _parseDate(a['createdAt'] ?? a['date']);
      final db = _parseDate(b['createdAt'] ?? b['date']);
      if (da == null || db == null) return 0;
      return recentFirst ? db.compareTo(da) : da.compareTo(db);
    });

    return filtered;
  }

  double _totalAmount(List<Map<String, dynamic>> expenses) {
    double total = 0;
    for (final item in expenses) {
      total += (item['amount'] as num?)?.toDouble() ?? 0;
    }
    return total;
  }

  Future<Directory> _downloadDirectory() async {
    final download = Directory('/storage/emulated/0/Download');
    if (await download.exists()) return download;
    return await getApplicationDocumentsDirectory();
  }

  Future<void> _saveExpensePdf(List<Map<String, dynamic>> expenses) async {
    setState(() => isSavingPdf = true);

    try {
      await Permission.storage.request();

      final libraryName =
          await LibraryBrandingService().loadCurrentLibraryName();
      final total = _totalAmount(expenses);
      final range = _rangeForFilter();
      final tableRows = List.generate(expenses.length, (index) {
        final item = expenses[index];
        final rawDate = item['createdAt'] ?? item['date'];

        return [
          '${index + 1}',
          (item['title'] ?? 'Expense').toString(),
          'Rs ${((item['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
          _formatDate(rawDate),
          _formatTime(rawDate),
        ];
      });

      final pdfBytes = await ExpensesHistoryScreen.buildExpenseReportPdf(
        libraryName: libraryName,
        filterLabel: selectedFilter,
        fromDateText: _formatDate(range.start),
        toDateText: _formatDate(range.end),
        totalRecords: expenses.length,
        totalAmount: total,
        tableRows: tableRows,
      );

      final dir = await _downloadDirectory();
      final file = File(
        '${dir.path}/expenses_report_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );

      await file.writeAsBytes(pdfBytes);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF saved successfully: ${file.path}'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(e, fallback: 'PDF save failed.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => isSavingPdf = false);
    }
  }

  Future<void> _deleteExpense(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: const Text('Kya aap is expense ko delete karna chahte ho?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );

    if (ok == true) {
      await FirestoreService.instance.deleteExpense(id);
      await _loadExpenses(refresh: true);
    }
  }

  Future<void> _editExpense(Map<String, dynamic> expense) async {
    final titleCtrl = TextEditingController(text: (expense['title'] ?? '').toString());
    final amountCtrl = TextEditingController(
      text: ((expense['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0),
    );

    final save = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit Expense'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );

    if (save == true) {
      await FirestoreService.instance.updateExpense(
        id: expense['id'].toString(),
        title: titleCtrl.text.trim(),
        amount: double.tryParse(amountCtrl.text.trim()) ?? 0,
      );
      await _loadExpenses(refresh: true);
    }
  }

  Widget _topBar() {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, size: 30),
        ),
        const Expanded(
          child: Text(
            'Expenses History',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
          ),
        ),
        IconButton(
          onPressed: _pickDateRange,
          icon: const Icon(Icons.calendar_month_rounded, size: 28),
        ),
      ],
    );
  }

  Widget _headerCard(List<Map<String, dynamic>> expenses) {
    return LayoutBuilder(
      builder: (context, box) {
        final small = box.maxWidth < 380;

        return Container(
          width: double.infinity,
          padding: EdgeInsets.all(small ? 16 : 22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              colors: [Color(0xffff9800), Color(0xffff6d00), Color(0xffff3d4f)],
            ),
            boxShadow: const [
              BoxShadow(color: Color(0x35ff6d00), blurRadius: 22, offset: Offset(0, 12)),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: small ? 34 : 38,
                backgroundColor: Colors.white24,
                child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 36),
              ),
              SizedBox(width: small ? 12 : 18),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expenses Summary',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 7),
                    Text(
                      'Track and manage your expenses',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: isSavingPdf ? null : () => _saveExpensePdf(expenses),
                icon: isSavingPdf
                    ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: Text(isSavingPdf ? 'Saving' : 'Save PDF'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xffff3d4f),
                  elevation: 0,
                  padding: EdgeInsets.symmetric(horizontal: small ? 10 : 15, vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  textStyle: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _filterRow() {
    final width = MediaQuery.of(context).size.width;
    final isSmall = width < 360;

    final filterBox = _whiteBox(
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selectedFilter,
          isExpanded: true,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          items: const [
            DropdownMenuItem(value: 'Daily', child: Text('Today')),
            DropdownMenuItem(value: 'Weekly', child: Text('This Week')),
            DropdownMenuItem(value: 'Monthly', child: Text('This Month')),
            DropdownMenuItem(value: 'Yearly', child: Text('This Year')),
            DropdownMenuItem(value: 'Custom', child: Text('Custom Date')),
          ],
          onChanged: (value) {
            if (value == null) return;
            if (value == 'Custom') {
              _pickDateRange();
            } else {
              setState(() {
                selectedFilter = value;
                customRange = null;
              });
            }
          },
        ),
      ),
    );

    final searchBox = _whiteBox(
      child: TextField(
        onChanged: (v) => setState(() => searchText = v),
        decoration: const InputDecoration(
          border: InputBorder.none,
          icon: Icon(Icons.search_rounded),
          hintText: 'Search...',
        ),
      ),
    );

    if (isSmall) {
      return Column(
        children: [
          filterBox,
          const SizedBox(height: 10),
          searchBox,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: filterBox),
        const SizedBox(width: 10),
        Expanded(child: searchBox),
      ],
    );
  }

  Widget _whiteBox({required Widget child}) {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(color: Color(0x12000000), blurRadius: 15, offset: Offset(0, 7)),
        ],
      ),
      child: Center(child: child),
    );
  }

  Widget _summaryCard(List<Map<String, dynamic>> expenses) {
    final total = _totalAmount(expenses);
    final range = _rangeForFilter();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(color: Color(0x12000000), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: GridView.count(
        crossAxisCount: MediaQuery.of(context).size.width < 360 ? 1 : 2,
        childAspectRatio: MediaQuery.of(context).size.width < 360 ? 3.2 : 2.25,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          _miniSummary(Icons.receipt_long_rounded, 'Total Records', '${expenses.length}', const Color(0xff7c3aed)),
          _miniSummary(Icons.currency_rupee_rounded, 'Total Expense', '₹ ${total.toStringAsFixed(0)}', const Color(0xff16a34a)),
          InkWell(
            onTap: _pickDateRange,
            borderRadius: BorderRadius.circular(16),
            child: _miniSummary(Icons.calendar_month_rounded, 'From Date', _formatDate(range.start), const Color(0xff2563eb)),
          ),
          InkWell(
            onTap: _pickDateRange,
            borderRadius: BorderRadius.circular(16),
            child: _miniSummary(Icons.event_available_rounded, 'To Date', _formatDate(range.end), const Color(0xffff6d00)),
          ),
        ],
      ),
    );
  }

  Widget _miniSummary(IconData icon, String title, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(.04),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: color.withOpacity(.13),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xff6b7280), fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle() {
    return Row(
      children: [
        const Expanded(
          child: Text('All Expenses',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xff111827))),
        ),
        TextButton.icon(
          onPressed: () => setState(() => recentFirst = !recentFirst),
          label: Text(recentFirst ? 'Recent First' : 'Old First'),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xffff6d00),
            textStyle: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }

  IconData _expenseIcon(String title) {
    final t = title.toLowerCase();
    if (t.contains('water')) return Icons.water_drop_rounded;
    if (t.contains('electric')) return Icons.bolt_rounded;
    if (t.contains('rent')) return Icons.apartment_rounded;
    if (t.contains('station')) return Icons.edit_rounded;
    if (t.contains('clean')) return Icons.cleaning_services_rounded;
    return Icons.payments_rounded;
  }

  Color _expenseColor(String title) {
    final t = title.toLowerCase();
    if (t.contains('water')) return const Color(0xff6366f1);
    if (t.contains('electric')) return const Color(0xff8b5cf6);
    if (t.contains('rent')) return const Color(0xff22c55e);
    if (t.contains('station')) return const Color(0xff2563eb);
    if (t.contains('clean')) return const Color(0xffec4899);
    return const Color(0xffff6d00);
  }

  String _category(String title) {
    final t = title.toLowerCase();
    if (t.contains('water') || t.contains('electric')) return 'Utilities';
    if (t.contains('rent')) return 'Rent';
    if (t.contains('clean')) return 'Maintenance';
    return 'Others';
  }

  Widget _expenseCard(Map<String, dynamic> expense) {
    final title = (expense['title'] ?? expense['name'] ?? 'Expense').toString();
    final amount = (expense['amount'] as num?)?.toDouble() ?? 0;
    final rawDate = expense['createdAt'] ?? expense['date'];
    final color = _expenseColor(title);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(color: Color(0x11000000), blurRadius: 13, offset: Offset(0, 6)),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: color.withOpacity(.85),
            child: Icon(_expenseIcon(title), color: Colors.white, size: 27),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xff111827))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.calendar_month_rounded, size: 15, color: Color(0xff6b7280)),
                        const SizedBox(width: 4),
                        Text(_formatDate(rawDate),
                            style: const TextStyle(color: Color(0xff6b7280), fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.access_time_rounded, size: 15, color: Color(0xff6b7280)),
                        const SizedBox(width: 4),
                        Text(_formatTime(rawDate),
                            style: const TextStyle(color: Color(0xff6b7280), fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: color.withOpacity(.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(_category(title),
                      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('₹ ${amount.toStringAsFixed(0)}',
                  style: const TextStyle(color: Color(0xffff3d4f), fontSize: 17, fontWeight: FontWeight.w900)),
              SizedBox(
                height: 30,
                width: 36,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  onSelected: (value) {
                    if (value == 'edit') _editExpense(expense);
                    if (value == 'delete') _deleteExpense(expense['id'].toString());
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyBox() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 45),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
      child: const Column(
        children: [
          Icon(Icons.inbox_rounded, size: 45, color: Color(0xff94a3b8)),
          SizedBox(height: 10),
          Text('No expense history found',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xff64748b))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff8fbff),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => _loadExpenses(refresh: true),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    MediaQuery.of(context).size.width < 360 ? 12 : 16,
                    8,
                    MediaQuery.of(context).size.width < 360 ? 12 : 16,
                    110,
                  ),
                  child: Builder(
                    builder: (context) {
                      final filteredExpenses = _applyFilter(_expenses);

                      return Column(
                        children: [
                          _topBar(),
                          const SizedBox(height: 12),
                          _headerCard(filteredExpenses),
                          const SizedBox(height: 18),
                          _filterRow(),
                          const SizedBox(height: 18),
                          _summaryCard(filteredExpenses),
                          const SizedBox(height: 18),
                          _sectionTitle(),
                          const SizedBox(height: 8),
                          if (_errorMessage != null)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: const Color(0xffffcaca),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: Color(0xffff3d4f),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _errorMessage!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        _loadExpenses(refresh: true),
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            )
                          else if (filteredExpenses.isEmpty)
                            _emptyBox()
                          else
                            ...filteredExpenses.map(_expenseCard),
                          if (_hasMore && searchText.trim().isEmpty) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: _isLoadingMore
                                    ? null
                                    : () => _loadExpenses(refresh: false),
                                child: _isLoadingMore
                                    ? const SizedBox(
                                        height: 18,
                                        width: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('Load More'),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }
}
