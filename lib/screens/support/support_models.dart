import 'package:flutter/material.dart';

/// FAQ Model
class FaqModel {
  final String id;
  final String category;
  final String question;
  final String answer;
  final IconData icon;
  final bool isPopular;

  const FaqModel({
    required this.id,
    required this.category,
    required this.question,
    required this.answer,
    required this.icon,
    this.isPopular = false,
  });
}

/// Default FAQs for Suneha Library
class SupportModels {
  static const List<FaqModel> faqs = [
    FaqModel(
      id: 'student_add',
      category: 'Student',
      question: 'How do I add a student?',
      answer:
      'Open the Add Student screen, enter student details, fee, validity, and seat, then tap Save Student.',
      icon: Icons.person_add_alt_1_rounded,
      isPopular: true,
    ),
    FaqModel(
      id: 'fee_pending',
      category: 'Fee',
      question: 'How do I clear pending fee?',
      answer:
      'Open the student profile, tap Add Fee, and collect the pending amount.',
      icon: Icons.payments_rounded,
      isPopular: true,
    ),
    FaqModel(
      id: 'wallet',
      category: 'Wallet',
      question: 'What is advance wallet?',
      answer:
      'Extra payment after clearing pending fee is automatically saved in wallet or advance balance.',
      icon: Icons.account_balance_wallet_rounded,
    ),
    FaqModel(
      id: 'seat_change',
      category: 'Seat',
      question: 'How do I change a seat?',
      answer:
      'Open the student profile, select Change Seat, and assign a new available seat.',
      icon: Icons.event_seat_rounded,
    ),
    FaqModel(
      id: 'receipt',
      category: 'Receipt',
      question: 'How do I download a receipt?',
      answer:
      'After fee payment, you can download or share the PDF from the Receipt screen.',
      icon: Icons.receipt_long_rounded,
    ),
    FaqModel(
      id: 'backup',
      category: 'Backup',
      question: 'Is data backed up?',
      answer:
      'Yes. Data is securely saved in Firebase Firestore cloud.',
      icon: Icons.cloud_done_rounded,
    ),
    FaqModel(
      id: 'login',
      category: 'Account',
      question: 'What should I do if login has an issue?',
      answer:
      'Check your internet connection and log in with the correct account. If the issue continues, contact Help & Support.',
      icon: Icons.lock_person_rounded,
    ),
  ];

  static const List<String> categories = [
    'All',
    'Student',
    'Fee',
    'Wallet',
    'Seat',
    'Receipt',
    'Backup',
    'Account',
  ];
}
