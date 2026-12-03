import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my123/screens/splash_screen.dart';

void main() {
  for (final viewport in <({String label, Size size, double scale})>[
    (label: 'compact phone 320px', size: const Size(320, 640), scale: 1.3),
    (label: 'standard phone 360px', size: const Size(360, 780), scale: 1.0),
    (label: 'tablet 800px', size: const Size(800, 1024), scale: 1.0),
  ]) {
    testWidgets(
      'SplashScreen displays app launcher icon cleanly on ${viewport.label}',
      (tester) async {
        tester.view.physicalSize = viewport.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: viewport.size,
                textScaler: TextScaler.linear(viewport.scale),
              ),
              child: const SplashScreen(),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));

        final imageFinder = find.byType(Image);
        expect(imageFinder, findsOneWidget);
        final imageWidget = tester.widget<Image>(imageFinder);
        final assetProvider = imageWidget.image as AssetImage;
        expect(assetProvider.assetName, 'assets/sunehalibicon.png');
        expect(find.text('Suneha Library'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
