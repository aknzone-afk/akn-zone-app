// Owner 19-Dec-2026: a design opens straight on its own photo; SEE PHOTO and
// SEE VIDEO under it; the video really plays below the photo. Run by hand:
//   gh workflow run store-shots.yml -f target=integration_test/design_video_test.dart
import 'dart:convert';

import 'package:catalog_app/app.dart' show appRouter;
import 'package:catalog_app/main.dart' as app;
import 'package:catalog_app/providers/providers.dart';
import 'package:catalog_app/services/model_pics.dart';
import 'package:catalog_app/widgets/design_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester t, num seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  testWidgets('see photo / see video', (t) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('pick_guide_v1', true); // the first-time box is not what is tested here
    await p.setString('account_v1', jsonEncode({
      'mobile': '9999900001', 'india': true, 'status': 'approved', 'kind': 'existing',
      'party': 'SHREE FASHION', 'cust': {'billName': 'SHREE FASHION', 'country': 'India', 'pincode': '395002',
        'address': 'Ring Road', 'kind': 'old', 'mobile': '9999900001', 'transport': 'COURIER', 'bookingPlace': 'SURAT'},
    }));
    app.main();
    await wait(t, 20);
    await binding.convertFlutterSurfaceToImage();
    await wait(t, 60); // first launch: live catalogue

    final c = ProviderScope.containerOf(t.element(find.byType(Navigator).first));
    final pics = await c.read(modelPicsProvider.future);
    final vids = await c.read(designVideosProvider.future);
    final photos = c.read(photosProvider);
    final both = photos.where((x) => modelPicsOf(vids, x.designNumber).isNotEmpty && modelPicsOf(pics, x.designNumber).isNotEmpty).toList();
    final onlyVideo = photos.where((x) => modelPicsOf(vids, x.designNumber).isNotEmpty && modelPicsOf(pics, x.designNumber).isEmpty).toList();
    final onlyPhoto = photos.where((x) => modelPicsOf(vids, x.designNumber).isEmpty && modelPicsOf(pics, x.designNumber).isNotEmpty).toList();
    debugPrint('SV designs: both ${both.length}, only video ${onlyVideo.length}, only photo ${onlyPhoto.length}');
    expect(both, isNotEmpty);

    final photoBtn = find.byKey(const ValueKey('see-photo')), videoBtn = find.byKey(const ValueKey('see-video'));
    VideoPlayerController playing() => t.widget<VideoPlayer>(find.byType(VideoPlayer).first).controller;

    appRouter.go('/');
    await wait(t, 2);
    appRouter.push('/pick/${Uri.encodeComponent(both.first.id)}');
    for (var i = 0; i < 12; i++) {
      await wait(t, 0.5);
      expect(find.byType(PageView), findsNothing, reason: 'no photo may open by itself over the design');
    }
    await binding.takeScreenshot('v1_design_opens');
    expect(photoBtn, findsOneWidget);
    expect(videoBtn, findsOneWidget);
    expect(t.getCenter(photoBtn).dy, t.getCenter(videoBtn).dy);
    expect(t.getCenter(photoBtn).dx, lessThan(t.getCenter(videoBtn).dx));

    await t.tap(videoBtn);
    for (var i = 0; i < 60 && find.byType(VideoPlayer).evaluate().isEmpty; i++) {
      await wait(t, 0.5);
    }
    expect(find.byType(VideoPlayer), findsOneWidget);
    await wait(t, 4);
    final a = playing().value.position;
    await wait(t, 3);
    final b = playing().value.position;
    debugPrint('SV playing ${playing().value.isPlaying} ${playing().value.size} at $a then $b of ${playing().value.duration}');
    expect(b, isNot(a), reason: 'the video must move');
    await binding.takeScreenshot('v2_video_under_photo');
    expect(t.getTopLeft(find.byKey(const ValueKey('design-video'))).dy,
        greaterThanOrEqualTo(t.getBottomLeft(videoBtn).dy));

    await t.tap(find.byKey(const ValueKey('video-full')));
    await wait(t, 3);
    expect(playing().value.isPlaying, isTrue);
    await binding.takeScreenshot('v3_full_screen');
    await t.tap(find.byKey(const ValueKey('video-full-close')));
    await wait(t, 2);

    // another screen on top: the song stops; back: it goes on
    final ctl = playing();
    appRouter.push('/favorites');
    await wait(t, 3);
    expect(ctl.value.isPlaying, isFalse, reason: 'no song behind another screen');
    appRouter.pop();
    await wait(t, 3);
    expect(ctl.value.isPlaying, isTrue);

    await t.tap(videoBtn); // CLOSE VIDEO
    await wait(t, 2);
    expect(find.byType(DesignVideo), findsNothing);
    await t.tap(photoBtn);
    await wait(t, 1.5);
    await binding.takeScreenshot('v4_see_photo');
    await wait(t, 4);

    if (onlyVideo.isNotEmpty) {
      appRouter.pushReplacement('/pick/${Uri.encodeComponent(onlyVideo.first.id)}');
      await wait(t, 8);
      expect(photoBtn, findsNothing);
      await binding.takeScreenshot('v5_only_video');
    }
    if (onlyPhoto.isNotEmpty) {
      appRouter.pushReplacement('/pick/${Uri.encodeComponent(onlyPhoto.first.id)}');
      await wait(t, 8);
      expect(videoBtn, findsNothing);
      await binding.takeScreenshot('v6_only_photo');
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
