import 'package:flutter/material.dart';

class AdminTable extends StatelessWidget {
  final List<String> columns;
  final List<List<Widget>> rows;

  const AdminTable({
    super.key,
    required this.columns,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: columns.map((column) => DataColumn(label: Text(column))).toList(),
        rows: rows
            .map(
              (row) => DataRow(
                cells: row.map((cell) => DataCell(cell)).toList(),
              ),
            )
            .toList(),
      ),
    );
  }
}
