import 'package:flutter/material.dart';

import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../services/friendly_error_message.dart';
import '../student_view_screen.dart';

class ShiftStudentsScreen extends StatelessWidget {
  final String shiftId;
  final String shiftName;

  const ShiftStudentsScreen({
    super.key,
    required this.shiftId,
    required this.shiftName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff4f7fb),
      appBar: AppBar(
        title: Text(
          '$shiftName Students',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xff5b35f5),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<List<StudentModel>>(
        stream: FirestoreService.instance.studentsStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Text(
                friendlyErrorMessage(
                  snapshot.error,
                  fallback: 'Students load failed.',
                ),
                style: const TextStyle(color: Colors.red),
              ),
            );
          }

          final allStudents = snapshot.data ?? [];

          final students = allStudents.where((student) {
            return student.shiftId == shiftId;
          }).toList();

          if (students.isEmpty) {
            return const Center(
              child: Text(
                'No Students Found',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: students.length,
            itemBuilder: (context, index) {
              final student = students[index];

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => StudentViewScreen(student: student),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: const Color(0xffede9fe),
                        child: Text(
                          student.studentName.trim().isEmpty
                              ? 'S'
                              : student.studentName.trim()[0].toUpperCase(),
                          style: const TextStyle(
                            color: Color(0xff5b35f5),
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              student.studentCode.isEmpty
                                  ? student.studentName
                                  : '${student.studentName} · ${student.studentCode}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text('Seat: ${student.seatId}'),
                            Text('Room: ${student.roomName}'),
                            Text('Phone: ${student.phoneNumber}'),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios, size: 17),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
