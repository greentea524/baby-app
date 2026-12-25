import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/core/format/volume_entry.dart';
import 'package:baby_app/features/common/volume_field.dart';

/// The ruler under an amount field: drag for an amount instead of typing.
void main() {
  Future<({TextEditingController text, List<String> changes})> pump(
    WidgetTester tester, {
    String initial = '',
    VolumeUnit unit = VolumeUnit.ml,
  }) async {
    final text = TextEditingController(text: initial);
    final changes = <String>[];
    var current = unit;
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => VolumeField(
              controller: text,
              unit: current,
              ruler: true,
              autofocus: true,
              onUnitChanged: (u, t) => setState(() {
                current = u;
                text.text = t;
              }),
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (text: text, changes: changes);
  }

  String pill(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('volume-ruler-value')))
      .data!;

  Future<void> drag(WidgetTester tester, double dx) async {
    await tester.drag(
      find.byType(SingleChildScrollView),
      Offset(dx, 0),
      touchSlopX: 0,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('dragging sets the amount in 5 ml steps', (tester) async {
    final r = await pump(tester);
    // Starts at 100 ml with nothing set. 10 points a step: 40 to the
    // left is 4 steps, 120 ml.
    await drag(tester, -40);
    expect(r.text.text, '120');
    expect(pill(tester), '120 ml');
    // Told as typing would be, so the form knows it was edited.
    expect(r.changes.last, '120');
  });

  testWidgets('snaps to a step, never between', (tester) async {
    final r = await pump(tester);
    await drag(tester, -43);
    expect(int.parse(r.text.text) % 5, 0);
  });

  testWidgets('typing moves the ruler', (tester) async {
    final r = await pump(tester, initial: '60');
    expect(pill(tester), '60 ml');
    await tester.enterText(find.byType(TextField), '150');
    await tester.pump();
    expect(pill(tester), '150 ml');
    // And a drag goes on from there: two steps right of 150.
    await drag(tester, -20);
    expect(r.text.text, '160');
  });

  testWidgets('quarter ounces in fl oz', (tester) async {
    // 100 ml is 3.5 fl oz; three quarter-ounce steps on is 4.25.
    final r = await pump(tester, unit: VolumeUnit.flOz);
    await drag(tester, -30);
    expect(r.text.text, '4.25');
    expect(pill(tester), '4.25 fl oz');
  });

  testWidgets('the keyboard stays down: the ruler is the point', (
    tester,
  ) async {
    await pump(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autofocus, isFalse);
  });

  testWidgets('a screen reader can step it', (tester) async {
    final handle = tester.ensureSemantics();
    final r = await pump(tester, initial: '100');
    final node = tester.getSemantics(find.bySemanticsLabel('Amount').last);
    expect(node.value, '100 ml');
    // The action a screen reader's swipe up sends.
    tester
        .widget<Semantics>(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.slider == true,
          ),
        )
        .properties
        .onIncrease!();
    await tester.pump();
    expect(r.text.text, '105');
    handle.dispose();
  });

  testWidgets('mouse drag moves the ruler on desktop', (tester) async {
    final r = await pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SingleChildScrollView)),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(r.text.text, '120');
    expect(pill(tester), '120 ml');
  });

  testWidgets('fades both edges into the surrounding surface', (tester) async {
    await pump(tester);
    final mask = tester.widget<ShaderMask>(find.byType(ShaderMask));
    expect(mask.blendMode, BlendMode.dstIn);
  });
}
