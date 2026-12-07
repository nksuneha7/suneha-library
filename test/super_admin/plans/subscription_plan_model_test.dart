import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/super_admin/modules/plans/models/subscription_plan_model.dart';
import 'package:my123/super_admin/modules/plans/widgets/plan_form.dart';

void main() {
  group('SubscriptionPlanModel', () {
    test('old plan document without new fields deserializes safely', () {
      final plan = SubscriptionPlanModel.fromMap('basic', {
        'name': 'Basic',
        'description': 'Starter plan',
        'studentLimit': 120,
        'deviceLimit': 2,
        'prices': {'monthly': 249, 'sixMonth': 1349, 'yearly': 2349},
        'features': {'reports': true},
      });

      expect(plan.maxActiveStudents, 120);
      expect(plan.maxDevices, 2);
      expect(plan.maxRooms, 0);
      expect(plan.maxTotalSeats, 0);
      expect(plan.maxSeatsPerRoom, 200);
      expect(plan.maxSeatCreatePerOperation, 200);
      expect(plan.schemaVersion, 1);
      expect(plan.planVersion, 1);
    });

    test('legacy studentLimit and deviceLimit map to canonical fields', () {
      final plan = SubscriptionPlanModel.fromMap('legacy', {
        'studentLimit': 80,
        'deviceLimit': 1,
      });

      expect(plan.maxActiveStudents, 80);
      expect(plan.maxDevices, 1);
      expect(plan.studentLimit, 80);
      expect(plan.deviceLimit, 1);
    });

    test('new plan round trip preserves entitlement values', () {
      final plan = SubscriptionPlanModel.empty().copyWith(
        name: 'Pro',
        maxRooms: 4,
        maxTotalSeats: 200,
        maxActiveStudents: 160,
        maxShifts: 6,
        maxDevices: 3,
        maxExpenseEntriesPerMonth: 300,
        maxFeePaymentsPerMonth: 600,
        maxSeatsPerRoom: 80,
        maxSeatCreatePerOperation: 40,
        schemaVersion: 2,
        planVersion: 5,
        features: {
          'reports': true,
          'excelExport': true,
          'backup': true,
          'studentApp': true,
        },
      );

      final restored = SubscriptionPlanModel.fromMap('pro', plan.toMap());

      expect(restored.maxRooms, 4);
      expect(restored.maxTotalSeats, 200);
      expect(restored.maxActiveStudents, 160);
      expect(restored.maxShifts, 6);
      expect(restored.maxDevices, 3);
      expect(restored.maxExpenseEntriesPerMonth, 300);
      expect(restored.maxFeePaymentsPerMonth, 600);
      expect(restored.maxSeatsPerRoom, 80);
      expect(restored.maxSeatCreatePerOperation, 40);
      expect(restored.schemaVersion, 2);
      expect(restored.planVersion, 5);
      expect(restored.features['excelExport'], true);
      expect(restored.features['backup'], true);
      expect(restored.includesStudentApp, true);
    });

    test('unlimited values serialize as zero', () {
      final map = SubscriptionPlanModel.empty().toMap();

      expect(map['maxRooms'], 0);
      expect(map['maxTotalSeats'], 0);
      expect(map['maxActiveStudents'], 0);
      expect(map['maxShifts'], 0);
      expect(map['maxDevices'], 0);
      expect(map['maxExpenseEntriesPerMonth'], 0);
      expect(map['maxFeePaymentsPerMonth'], 0);
    });
  });

  testWidgets('plan form rejects negative limit values', (tester) async {
    var submitted = false;
    final plan = SubscriptionPlanModel.empty().copyWith(
      name: 'Basic',
      maxRooms: 10,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanForm(
            initialPlan: plan,
            onSubmit: (_) async {
              submitted = true;
            },
          ),
        ),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Rooms'),
      '-1',
    );
    final saveButton = find.widgetWithText(FilledButton, 'Save Plan');
    final formScrollable = find.byWidgetPredicate(
      (widget) {
        return widget is Scrollable &&
            widget.restorationId != 'editable' &&
            widget.axisDirection == AxisDirection.down;
      },
      description: 'main vertical PlanForm page Scrollable',
    );
    expect(formScrollable, findsOneWidget);
    final scrollableState = tester.state<ScrollableState>(formScrollable);
    expect(scrollableState.position.maxScrollExtent, greaterThan(600));

    for (var attempt = 0; attempt < 12; attempt++) {
      if (saveButton.hitTestable().evaluate().isNotEmpty) {
        break;
      }
      await tester.drag(formScrollable, const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 100));
    }

    final hittableSaveButton = saveButton.hitTestable();
    expect(hittableSaveButton, findsOneWidget);

    await tester.tap(hittableSaveButton);
    await tester.pump(const Duration(milliseconds: 100));

    expect(submitted, false);
    expect(find.text('Cannot be negative'), findsOneWidget);
  });
}
