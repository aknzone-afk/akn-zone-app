// Owner 3-Dec-2026: "select all button in daily update in a single date".
// The bar over one day's designs: one tap ticks every design of that day, a second tap clears them.
import 'package:catalog_app/providers/providers.dart';
import 'package:catalog_app/screens/daily_feed_screen.dart' show DailySelectAllBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester t, List<String> ids) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: Scaffold(body: DailySelectAllBar(ids: ids))),
    ));
    return c;
  }

  const day = ['d1', 'd2', 'd3'];
  final btn = find.byKey(const ValueKey('daily-select-all'));

  testWidgets('shows SELECT ALL with the day\'s count, before anything is ticked', (t) async {
    await pump(t, day);
    expect(btn, findsOneWidget);
    expect(find.text('SELECT ALL (3)'), findsOneWidget);
  });

  testWidgets('one tap ticks every design of the day, and the button turns to UNSELECT ALL', (t) async {
    final c = await pump(t, day);
    await t.tap(btn);
    await t.pump();
    expect(c.read(selectionProvider), {'d1', 'd2', 'd3'});
    expect(find.text('UNSELECT ALL'), findsOneWidget);
  });

  testWidgets('a second tap clears the ticks', (t) async {
    final c = await pump(t, day);
    await t.tap(btn);
    await t.pump();
    await t.tap(btn);
    await t.pump();
    expect(c.read(selectionProvider), isEmpty);
    expect(find.text('SELECT ALL (3)'), findsOneWidget);
  });

  testWidgets('some designs already ticked -> SELECT ALL ticks the rest', (t) async {
    final c = await pump(t, day);
    c.read(selectionProvider.notifier).toggle('d2');
    await t.pump();
    expect(find.text('SELECT ALL (3)'), findsOneWidget);
    await t.tap(btn);
    await t.pump();
    expect(c.read(selectionProvider), {'d1', 'd2', 'd3'});
  });

  testWidgets('ticks left from another folder are replaced by this day\'s designs, never mixed in', (t) async {
    final c = await pump(t, day);
    c.read(selectionProvider.notifier).selectAll(['other-folder-photo']);
    await t.pump();
    await t.tap(btn);
    await t.pump();
    expect(c.read(selectionProvider), {'d1', 'd2', 'd3'});
  });

  testWidgets('a day with no designs shows no button', (t) async {
    await pump(t, const []);
    expect(btn, findsNothing);
  });
}
