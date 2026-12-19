// Owner 19-Dec-2026: a design opens straight on its own photo; SEE PHOTO and
// SEE VIDEO under it; the video plays under the photo, full screen can be turned. Run by hand:
//   gh workflow run store-shots.yml -f target=integration_test/design_video_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:catalog_app/app.dart' show appRouter;
import 'package:catalog_app/main.dart' as app;
import 'package:catalog_app/providers/providers.dart';
import 'package:catalog_app/services/model_pics.dart';
import 'package:catalog_app/services/whatsapp_share.dart';
import 'package:catalog_app/widgets/design_video.dart';
import 'package:catalog_app/widgets/share_designs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

    Finder k(String key) => find.byKey(ValueKey(key));
    int ms() => playing().value.position.inMilliseconds;
    Future<void> bar() async { // the bar goes by itself after 3 s: bring it back
      if (k('video-play').evaluate().isEmpty) {
        await t.tap(k('video-picture'));
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(k('video-play'), findsOneWidget);
    }

    await t.tap(videoBtn);
    for (var i = 0; i < 60 && find.byType(VideoPlayer).evaluate().isEmpty; i++) {
      await wait(t, 0.5);
    }
    expect(find.byType(VideoPlayer), findsOneWidget);
    await wait(t, 4);
    // photo, the video right under it, then the buttons with CLOSE VIDEO
    final box = t.getRect(k('inline-video')), photoBox = t.getRect(k('pick-photo-swipe'));
    debugPrint('SV photo bottom ${photoBox.bottom.round()}, video ${box.top.round()}-${box.bottom.round()}, button ${t.getRect(videoBtn).top.round()}');
    expect(box.top - photoBox.bottom, inInclusiveRange(0, 12));
    expect(t.getRect(videoBtn).top, greaterThanOrEqualTo(box.bottom));
    expect(find.text('CLOSE VIDEO'), findsOneWidget);
    final a = playing().value.position;
    await wait(t, 3);
    final b = playing().value.position;
    debugPrint('SV playing ${playing().value.isPlaying} at $a then $b of ${playing().value.duration}');
    expect(b, isNot(a), reason: 'the video must move');
    await binding.takeScreenshot('v2_video_under_photo');

    // pause, 5 s back, 5 s forward, the line, play
    await t.tap(k('video-play'));
    await wait(t, 1.5);
    expect(playing().value.isPlaying, isFalse);
    final p0 = ms();
    await wait(t, 4);
    expect(ms(), p0, reason: 'paused = the picture stands still');
    await t.tap(k('video-back'));
    await wait(t, 2);
    final p1 = ms();
    expect(p1, closeTo((p0 - 5000).clamp(0, 1 << 30), 700));
    await t.tap(k('video-forward'));
    await wait(t, 2);
    expect(ms(), closeTo(p1 + 5000, 700));
    await t.tapAt(t.getCenter(k('video-line')));
    await wait(t, 2);
    final end = playing().value.duration.inMilliseconds;
    debugPrint('SV paused at $p0, back $p1, middle of the line ${ms()} of $end');
    expect(ms(), closeTo(end / 2, end * 0.1));
    await binding.takeScreenshot('v3_paused');
    await t.drag(k('video-line'), const Offset(-400, 0)); // pull it to the start
    await wait(t, 2);
    expect(ms(), lessThan(end * 0.1));
    expect(playing().value.isPlaying, isFalse, reason: 'moving the line does not start a paused video');
    await t.tap(k('video-inline-picture')); // a tap on the picture plays it
    await wait(t, 1.5);
    expect(playing().value.isPlaying, isTrue);

    // full screen: the same video goes on; after 3 s nothing but the video
    final before = ms();
    await t.tap(k('video-full'));
    await wait(t, 5);
    expect(playing().value.isPlaying, isTrue);
    expect(ms(), greaterThan(before));
    expect(k('video-play'), findsNothing, reason: 'only the video is left on the screen');
    final pic = t.getRect(find.byType(VideoPlayer));
    await binding.takeScreenshot('v4_full_screen');
    await bar();
    await t.tap(k('video-play'));
    await wait(t, 1);

    // ROTATE: the video fills the long side of the upright phone, the bar works there too
    await t.tap(k('video-turn'));
    await wait(t, 1);
    final big = t.getRect(find.byType(VideoPlayer));
    expect(big.height, greaterThan(big.width));
    expect(big.width * big.height, greaterThan(pic.width * pic.height * 1.8));
    await t.tap(k('video-play'));
    await wait(t, 1.5);
    expect(playing().value.isPlaying, isTrue);
    await binding.takeScreenshot('v5_rotated');
    await bar();
    await t.tap(k('video-turn'));
    await wait(t, 1);
    expect(t.getRect(find.byType(VideoPlayer)).width, greaterThan(t.getRect(find.byType(VideoPlayer)).height));

    // the phone itself turned sideways
    await SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft]);
    await wait(t, 4);
    final land = MediaQuery.sizeOf(t.element(k('design-video')));
    debugPrint('SV phone sideways: $land, video ${t.getRect(find.byType(VideoPlayer))}');
    if (land.width > land.height) {
      expect(t.getRect(find.byType(VideoPlayer)).height, greaterThan(land.height * 0.75));
      await bar();
      expect(k('video-turn'), findsNothing);
      await binding.takeScreenshot('v6_phone_sideways');
    }

    // another screen on top: the song stops; back: it goes on
    final ctl = playing();
    Navigator.of(t.element(k('design-video'))).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await wait(t, 2);
    expect(ctl.value.isPlaying, isFalse, reason: 'no song behind another screen');
    Navigator.of(t.element(find.byType(Scaffold).last)).pop();
    await wait(t, 2);
    expect(ctl.value.isPlaying, isTrue);

    await bar();
    await t.tap(k('video-close'));
    await wait(t, 4);
    expect(find.byType(DesignVideoPage), findsNothing);
    expect(playing().value.isPlaying, isTrue, reason: 'it goes on under the photo');
    await t.tap(videoBtn); // CLOSE VIDEO
    await wait(t, 2);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(find.text('SEE VIDEO'), findsOneWidget);
    final back = MediaQuery.sizeOf(t.element(photoBtn));
    expect(back.height, greaterThan(back.width), reason: 'the app is upright again');
    await binding.takeScreenshot('v7_back_on_design');
    await t.tap(photoBtn);
    await wait(t, 1.5);
    await binding.takeScreenshot('v8_see_photo');
    await wait(t, 4);

    if (onlyVideo.isNotEmpty) {
      appRouter.pushReplacement('/pick/${Uri.encodeComponent(onlyVideo.first.id)}');
      await wait(t, 8);
      expect(photoBtn, findsNothing);
      await binding.takeScreenshot('v9_only_video');
    }
    if (onlyPhoto.isNotEmpty) {
      appRouter.pushReplacement('/pick/${Uri.encodeComponent(onlyPhoto.first.id)}');
      await wait(t, 8);
      expect(videoBtn, findsNothing);
      await binding.takeScreenshot('v9_only_photo');
    }

    // owner 19-Dec: share photos & videos together — the real files, in order
    final pick = [both.first, if (onlyPhoto.isNotEmpty) onlyPhoto.first];
    appRouter.go('/');
    await wait(t, 3);
    final home = t.element(find.byType(Scaffold).first);
    final sheet = showModalBottomSheet<ShareChoice>(
        context: home, isScrollControlled: true, builder: (_) => PriceModeSheet(photos: pick));
    await wait(t, 3);
    await binding.takeScreenshot('v91_share_sheet');
    await t.tap(k('share-mode-order-videos'));
    await wait(t, 1);
    final choice = (await sheet)!;
    var n = 0;
    final job = WhatsAppShare.prepareFiles(
        photos: pick, editService: c.read(editServiceProvider), dio: c.read(dioProvider),
        videos: choice.videos, onVideo: () => n++);
    var finished = false;
    unawaited(job.whenComplete(() => finished = true));
    for (var i = 0; i < 240 && !finished; i++) {
      await wait(t, 0.5);
    }
    final ready = await job;
    debugPrint('SV share: ${[for (final f in ready.files) '${f.path.split('/').last} ${f.lengthSync()}']} missing ${ready.videosMissing}');
    expect(ready.videosMissing, 0);
    expect(n, choice.videos.expand((v) => v).length);
    expect([for (final f in ready.files) f.path.split('.').last], ['jpg', 'mp4', if (pick.length > 1) 'jpg']);
    expect(ready.files[1].lengthSync(), greaterThan(1000000));
  }, timeout: const Timeout(Duration(minutes: 8)));
}
