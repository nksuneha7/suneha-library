import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/widgets/hero_safe_indexed_stack.dart';

void main() {
  testWidgets(
    'inactive indexed pages cannot register competing default FAB heroes',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => HeroSafeIndexedStack(
              index: 0,
              children: [
                Scaffold(
                  floatingActionButton: FloatingActionButton(
                    key: const Key('active-fab'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(
                            body: Center(child: Text('Next route')),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Scaffold(
                  floatingActionButton: FloatingActionButton(
                    key: const Key('inactive-fab'),
                    onPressed: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('active-fab')));
      await tester.pumpAndSettle();

      expect(find.text('Next route'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
