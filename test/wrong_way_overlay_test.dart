import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:raasta/presentation/screens/drive/widgets/wrong_way_overlay.dart';

Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('hidden when not active', (tester) async {
    await tester.pumpWidget(host(WrongWayOverlay(
      active: false,
      acknowledged: false,
      demo: false,
      onAcknowledge: () {},
    )));
    expect(find.text('WRONG WAY'), findsNothing);
  });

  testWidgets('USE-3: full warning covers at least 40% of the screen',
      (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var taps = 0;
    await tester.pumpWidget(host(WrongWayOverlay(
      active: true,
      acknowledged: false,
      demo: false,
      onAcknowledge: () => taps++,
    )));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('WRONG WAY'), findsOneWidget);
    expect(find.text('غلط سمت'), findsOneWidget);
    final box = tester.getSize(find.byKey(const Key('wrong-way-full')));
    expect(box.height / 892, greaterThanOrEqualTo(0.40));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('I understand'));
    expect(taps, 1);
  });

  testWidgets('acknowledged shows the compact banner', (tester) async {
    await tester.pumpWidget(host(WrongWayOverlay(
      active: true,
      acknowledged: true,
      demo: true,
      onAcknowledge: () {},
    )));
    expect(find.byKey(const Key('wrong-way-banner')), findsOneWidget);
    expect(find.textContaining('DEMO'), findsOneWidget);
  });
}
