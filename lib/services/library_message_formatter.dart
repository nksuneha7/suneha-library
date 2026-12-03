import 'library_branding_service.dart';

/// Pure message formatters for WhatsApp reminders, receipts, and ledgers.
class LibraryMessageFormatter {
  const LibraryMessageFormatter._();

  static String _resolvedLibraryName(String libraryName) {
    return LibraryBrandingService.resolveReceiptLibraryName(
      historicalLibraryName: '',
      currentLibraryName: libraryName,
      fallbackLibraryName: 'Library',
    );
  }

  static String studentFeeReminder({
    required String libraryName,
    required String studentName,
    required double pendingAmount,
    required double totalPaid,
    required String dueDate,
    required bool isDue,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    final cleanDue = dueDate.trim().isEmpty ? '-' : dueDate.trim();

    if (pendingAmount > 0 || isDue) {
      return 'Dear $studentName,\n\n'
          'Your library fee is pending.\n'
          'Pending Amount: ₹${pendingAmount.toStringAsFixed(0)}\n'
          'Due Date: $cleanDue\n\n'
          'Please pay soon.\n'
          '- $cleanLibrary\n\n'
          '${LibraryBrandingService.poweredByFooter}';
    }

    return 'Dear $studentName,\n\n'
        'Your library fee is paid.\n'
        'Paid Amount: ₹${totalPaid.toStringAsFixed(0)}\n'
        'Next Due Date: $cleanDue\n\n'
        'Thank you.\n'
        '- $cleanLibrary\n\n'
        '${LibraryBrandingService.poweredByFooter}';
  }

  static String studentQuickFeeReminder({
    required String libraryName,
    required String studentName,
    required String statusText,
    required double pendingFee,
    required String dueDate,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    return 'Hello $studentName,\n'
        'Your library fee status: $statusText\n'
        'Pending Fee: ₹${pendingFee.toStringAsFixed(0)}\n'
        'Due Date: $dueDate\n\n'
        'Please pay your fee soon.\n'
        '- $cleanLibrary\n\n'
        '${LibraryBrandingService.poweredByFooter}\n';
  }

  static String alertFeeReminder({
    required String libraryName,
    required String studentName,
    required String status,
    required double pendingAmount,
    required String dueDate,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    return 'Hello $studentName,\n\n'
        'This is a fee reminder from $cleanLibrary.\n\n'
        'Status: $status\n'
        'Pending Amount: ₹${pendingAmount.toStringAsFixed(0)}\n'
        'Due Date: $dueDate\n\n'
        'Please pay your fee as soon as possible.\n\n'
        'Thank you.\n'
        '- $cleanLibrary\n\n'
        '${LibraryBrandingService.poweredByFooter}\n';
  }

  static String studentLedger({
    required String libraryName,
    required String studentName,
    required String fatherName,
    required String seatId,
    required String roomName,
    required String phoneNumber,
    required String studentType,
    required List<String> paymentLines,
    required double currentCycleFee,
    required double nextCycleFee,
    required double totalPaid,
    required double historyTotal,
    required double pendingFee,
    required String status,
    required String joinDate,
    required String dueDate,
    required int validityDays,
    required int totalPayments,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    final nextCycleLine = (nextCycleFee - currentCycleFee).abs() >= 0.01
        ? 'Next Cycle Fee: ₹${nextCycleFee.toStringAsFixed(0)}\n'
        : '';

    return '''
📒 Complete Library Ledger

Student Details:
Name: $studentName
Father Name: $fatherName
Seat: $seatId
Room: $roomName
Phone: $phoneNumber
Student Type: $studentType

Payment History:
${paymentLines.join('\n\n')}

Summary:
Current Cycle Fee: ₹${currentCycleFee.toStringAsFixed(0)}
${nextCycleLine}Total Paid: ₹${totalPaid.toStringAsFixed(0)}
History Total: ₹${historyTotal.toStringAsFixed(0)}
Pending Fee: ₹${pendingFee.toStringAsFixed(0)}
Status: $status
Join Date: $joinDate
Next Due Date: $dueDate
Validity: $validityDays days
Total Payments: $totalPayments

Thank you.
- $cleanLibrary

${LibraryBrandingService.poweredByFooter}
''';
  }

  static String feeReceiptWhatsApp({
    required String libraryName,
    required String receiptNo,
    required String studentName,
    required String fatherName,
    required String phone,
    required String seatId,
    required String studentType,
    required double amount,
    required double feeAmount,
    required String paymentDate,
    required String beforeDueDate,
    required String nextDueDate,
    required String validityDays,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    return '''
*${cleanLibrary.toUpperCase()}*
*Classic Fee Receipt*

Receipt No: $receiptNo
Student Name: $studentName
Father Name: $fatherName
Mobile: $phone
Seat ID: $seatId
Student Type: $studentType

Paid Amount: ₹${amount.toStringAsFixed(0)}
Cycle Fee: ₹${feeAmount.toStringAsFixed(0)}
Paid Date: $paymentDate
Previous Due Date: $beforeDueDate
Next Due Date: $nextDueDate
Validity Days: $validityDays

Thank you.

${LibraryBrandingService.poweredByFooter}
''';
  }

  static String attendanceAbsentReminder({
    required String libraryName,
    required String studentName,
    required String dateLabel,
    required String shiftName,
  }) {
    final cleanLibrary = _resolvedLibraryName(libraryName);
    final cleanShift =
        shiftName.trim().isEmpty ? 'Library' : shiftName.trim();
    return 'Hello $studentName,\n\n'
        'You were marked Absent today ($dateLabel) for the $cleanShift shift at $cleanLibrary.\n'
        'Please contact library desk if there is any update.\n\n'
        'Thank you.\n'
        '- $cleanLibrary\n\n'
        '${LibraryBrandingService.poweredByFooter}';
  }
}
