import 'package:cloud_firestore/cloud_firestore.dart';

class StudentModel {
  final String id;
  final String name;
  final String fatherName;
  final String mobile;
  final String address;
  final String className;
  final String rollNo;
  final String gender;
  final String joinDate;
  final double totalFee;
  final double paidFee;

  StudentModel({
    required this.id,
    required this.name,
    required this.fatherName,
    required this.mobile,
    required this.address,
    required this.className,
    required this.rollNo,
    required this.gender,
    required this.joinDate,
    required this.totalFee,
    required this.paidFee,
  });

  double get pendingFee {
    final value = totalFee - paidFee;
    return value < 0 ? 0 : value;
  }

  factory StudentModel.fromMap(String id, Map<String, dynamic> map) {
    return StudentModel(
      id: id,
      name: map['name'] ?? '',
      fatherName: map['fatherName'] ?? '',
      mobile: map['mobile'] ?? '',
      address: map['address'] ?? '',
      className: map['className'] ?? '',
      rollNo: map['rollNo'] ?? '',
      gender: map['gender'] ?? '',
      joinDate: map['joinDate'] ?? '',
      totalFee: (map['totalFee'] as num?)?.toDouble() ?? 0,
      paidFee: (map['paidFee'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toMapForCreate() {
    return {
      'name': name,
      'fatherName': fatherName,
      'mobile': mobile,
      'address': address,
      'className': className,
      'rollNo': rollNo,
      'gender': gender,
      'joinDate': joinDate,
      'totalFee': totalFee,
      'paidFee': paidFee,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  Map<String, dynamic> toMapForUpdate() {
    return {
      'name': name,
      'fatherName': fatherName,
      'mobile': mobile,
      'address': address,
      'className': className,
      'rollNo': rollNo,
      'gender': gender,
      'joinDate': joinDate,
      'totalFee': totalFee,
      'paidFee': paidFee,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  StudentModel copyWith({
    String? id,
    String? name,
    String? fatherName,
    String? mobile,
    String? address,
    String? className,
    String? rollNo,
    String? gender,
    String? joinDate,
    double? totalFee,
    double? paidFee,
  }) {
    return StudentModel(
      id: id ?? this.id,
      name: name ?? this.name,
      fatherName: fatherName ?? this.fatherName,
      mobile: mobile ?? this.mobile,
      address: address ?? this.address,
      className: className ?? this.className,
      rollNo: rollNo ?? this.rollNo,
      gender: gender ?? this.gender,
      joinDate: joinDate ?? this.joinDate,
      totalFee: totalFee ?? this.totalFee,
      paidFee: paidFee ?? this.paidFee,
    );
  }
}