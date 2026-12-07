// Store screenshots (owner 25-Oct-2026): opens the real app with the store
// review demo account and photographs the main screens. Run by the
// "Store screenshots" workflow on an Android emulator:
//   flutter drive --driver=test_driver/shots.dart --target=integration_test/store_shots_test.dart
import 'dart:convert';

import 'package:catalog_app/app.dart' show appRouter;
import 'package:catalog_app/main.dart' as app;
import 'package:catalog_app/models/photo.dart';
import 'package:catalog_app/providers/providers.dart';
import 'package:catalog_app/screens/daily_feed_screen.dart' show dailyFeedProvider;
import 'package:catalog_app/services/old_designs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester t, int seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('store screenshots', (t) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('account_v1', jsonEncode({
      'mobile': '9999900001', 'india': true, 'status': 'approved', 'kind': 'existing',
      'party': 'SHREE FASHION', 'cust': {'billName': 'SHREE FASHION', 'country': 'India', 'pincode': '395002',
        'address': 'Ring Road', 'kind': 'old', 'mobile': '9999900001', 'transport': 'COURIER', 'bookingPlace': 'SURAT'},
    }));
    app.main();
    await wait(t, 20);
    await binding.convertFlutterSurfaceToImage();
    await wait(t, 70); // first launch: live catalogue + covers

    Future<void> shot(String name, {int settle = 8}) async {
      await wait(t, settle);
      await binding.takeScreenshot(name);
    }

    final container = ProviderScope.containerOf(t.element(find.byType(Navigator).first));
    await shot('00_start');
    appRouter.go('/');
    await shot('01_home', settle: 12);

    // a folder full of designs
    final photos = container.read(photosProvider);
    final folders = <String, int>{};
    for (final ph in photos) {
      folders[ph.folder] = (folders[ph.folder] ?? 0) + 1;
    }
    final best = (folders.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    appRouter.push('/folder/${Uri.encodeComponent(best)}');
    await shot('02_folder', settle: 15);

    // daily update
    appRouter.go('/');
    await wait(t, 2);
    appRouter.push('/daily');
    await shot('03_daily', settle: 15);
    final days = await container.read(dailyFeedProvider.future);
    if (days.isNotEmpty) {
      appRouter.push('/daily/${days.first.date}');
      await shot('04_daily_day', settle: 15);
    }

    // one design full screen
    final withPrice = photos.where((x) => x.price != null).toList();
    final Photo one = (withPrice.isNotEmpty ? withPrice : photos)[photos.length ~/ 3 % (withPrice.isNotEmpty ? withPrice.length : photos.length)];
    appRouter.go('/');
    await wait(t, 2);
    appRouter.push('/photo/${Uri.encodeComponent(one.id)}', extra: [one.id]);
    await shot('05_photo', settle: 15);

    // colour / set picker
    appRouter.push('/pick/${Uri.encodeComponent(one.id)}');
    await shot('06_pick', settle: 12);
    // owner 7-Dec: no PREVIOUS / NEXT buttons — a left swipe on the photo
    // opens the next design.
    final swipe = find.byKey(const ValueKey('pick-photo-swipe'));
    if (swipe.evaluate().isNotEmpty) {
      // the first-time "How to select" box sits over the photo — close it first
      final okStart = find.text('OK, start');
      if (okStart.evaluate().isNotEmpty) {
        await t.tap(okStart.first);
        await t.pump(const Duration(milliseconds: 600));
      }
      await t.fling(swipe, const Offset(-320, 0), 1500);
      await shot('06b_pick_swiped', settle: 10);
    }

    // cart with a few designs
    final fav = container.read(favoritesProvider.notifier);
    for (final ph in withPrice.take(6)) {
      await fav.add(ph.id);
    }
    appRouter.go('/favorites');
    await shot('07_cart', settle: 15);

    // the order screen, scrolled to the "Designs not in app" box with one row filled in
    // (nothing is sent: PLACE ORDER is never tapped)
    appRouter.push('/order');
    await wait(t, 10);
    try {
      final box = find.byKey(const ValueKey('old-designs-box'));
      await t.scrollUntilVisible(box, 400, scrollable: find.byType(Scrollable).first, maxScrolls: 30);
      // a design that is in the shop's full photo set but NOT in the app
      final idx = await OldDesigns.index(container.read(dioProvider));
      final inApp = {
        for (final p in container.read(catalogPhotosProvider)) OldDesigns.catalogKey(p.designNumber ?? p.filename),
      };
      final key = idx.entries.where((e) => e.value.length >= 3 && !inApp.contains(e.key)).map((e) => e.key).firstOrNull ?? '3549';
      debugPrint('old design: trying $key (index ${idx.length} designs, ${inApp.length} in the app)');
      // straight into the field and the button's own action: the emulator's
      // keyboard is not connected, typed text does not stay in the field
      final field = t.widget<TextField>(find.byKey(const ValueKey('old-find')));
      field.controller!.text = key;
      await t.pump(const Duration(milliseconds: 300));
      t.widget<FilledButton>(find.byKey(const ValueKey('old-find-btn'))).onPressed!();
      await wait(t, 12); // the photos
      final photo0 = find.byKey(const ValueKey('old-photo-0'));
      debugPrint('old design: field "${field.controller!.text}", photo tiles ${photo0.evaluate().length}, '
          'looked at ${container.read(oldPhotosProvider).length}');
      await t.ensureVisible(box);
      await shot('07b_order_old_designs', settle: 6);
      // the first photo -> the same select screen as any design
      t.widget<GestureDetector>(photo0).onTap!();
      await shot('07c_old_design_select', settle: 12);
      // SET on such a photo numbers every saree, like on a catalogue photo (the cloud reads the photo once)
      final plus = find.byKey(const ValueKey('set-plus'));
      for (var i = 0; i < 20 && find.byKey(const ValueKey('old-layout-wait')).evaluate().isNotEmpty; i++) {
        await wait(t, 5);
      }
      t.widget<IconButton>(plus).onPressed!();
      await shot('07c2_old_design_one_set', settle: 4);
      t.widget<IconButton>(plus).onPressed!();
      await shot('07c3_old_design_two_sets', settle: 4);
      appRouter.pop();
      await wait(t, 3);
      // selected: it is one of the order's designs, with its photo
      final id0 = container.read(oldPhotosProvider).first;
      await container.read(favoritesProvider.notifier).add(id0);
      await wait(t, 3);
      // it is listed as a PRE ORDER in its own block under the amount, not among "Your designs"
      final pos = Scrollable.of(t.element(box)).position;
      pos.jumpTo((pos.pixels - 520).clamp(0.0, pos.maxScrollExtent));
      debugPrint('old design: pre order block ${find.byKey(const ValueKey('pre-order-box')).evaluate().length}');
      await shot('07d_old_design_in_order', settle: 8);
      // in the cart its tile carries the PRE ORDER stripe
      appRouter.go('/favorites');
      await wait(t, 6);
      try {
        await t.scrollUntilVisible(find.byKey(const ValueKey('pre-order-stripe')), 400,
            scrollable: find.byType(Scrollable).first, maxScrolls: 20);
      } catch (e) {
        debugPrint('old design: stripe not reached: $e');
      }
      await shot('07e_cart_pre_order_stripe', settle: 6);
      // owner 7-Dec-2026: the same "Design not in app?" box at the very bottom of the cart, under the last photo
      try {
        final cbox = find.byKey(const ValueKey('cart-old-designs-box'));
        await t.scrollUntilVisible(cbox, 400, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
        final cfield = t.widget<TextField>(find.byKey(const ValueKey('cart-old-find')));
        cfield.controller!.text = key;
        await t.pump(const Duration(milliseconds: 300));
        t.widget<FilledButton>(find.byKey(const ValueKey('cart-old-find-btn'))).onPressed!();
        await wait(t, 12); // the photos
        debugPrint('cart box: design $key, photo tiles ${find.byKey(const ValueKey('cart-old-photo-0')).evaluate().length}');
        await t.ensureVisible(cbox);
        await shot('07f_cart_design_not_in_app', settle: 6);
        // owner 7-Dec-2026 (2nd word): the NOT IN APP box between ORDER NOW and SHARE opens the same look-up
        t.widget<OutlinedButton>(find.byKey(const ValueKey('cart-not-in-app-btn'))).onPressed!();
        await wait(t, 3);
        final sheet = find.byKey(const ValueKey('cart-not-in-app-sheet'));
        final sfield = t.widget<TextField>(find.descendant(of: sheet, matching: find.byKey(const ValueKey('cart-old-find'))));
        sfield.controller!.text = key;
        await t.pump(const Duration(milliseconds: 300));
        t.widget<FilledButton>(find.descendant(of: sheet, matching: find.byKey(const ValueKey('cart-old-find-btn')))).onPressed!();
        await wait(t, 10);
        await shot('07g_cart_not_in_app_sheet', settle: 4);
        Navigator.of(t.element(sheet)).pop();
        await wait(t, 2);
      } catch (e) {
        debugPrint('cart box: $e');
        await shot('07f_cart_box_failed', settle: 2);
      }
      await container.read(favoritesProvider.notifier).toggle(id0); // the cart as it was
      await wait(t, 2);
    } catch (e) {
      debugPrint('order screen shot: $e');
      await shot('07x_order_old_designs_failed', settle: 4);
    }

    appRouter.go('/orders');
    await shot('08_orders', settle: 10);

    appRouter.go('/chat');
    await shot('09_chat', settle: 10);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
