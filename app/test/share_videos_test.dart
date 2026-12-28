import 'package:catalog_app/models/photo.dart';
import 'package:catalog_app/services/model_pics.dart';
import 'package:catalog_app/widgets/share_designs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _index = {
  '1444': ['v/1444.mp4'],
  '1444A': ['v/1444-A.mp4'],
  'N254': ['v/N254.mp4'],
};

Photo _photo(String design) => Photo.fromSqliteRow({
      'id': 'id-$design', 'filename': '$design.jpg', 'folder': 'F', 'design_number': design,
    });

void main() {
  test('each photo brings its own video, once', () {
    expect(videosToShare(_index, ['1444 (A)', '1444 (B)', '99', 'N254 (1)', 'N254', 'N254', null]), [
      ['v/1444-A.mp4'], [], [], [], ['v/N254.mp4'], [], [],
    ]);
    expect(videosToShare(null, ['1444']), [[]]);
  });

  Future<ShareChoice? Function()> open(WidgetTester t, List<String> designs) async {
    ShareChoice? got;
    await t.pumpWidget(ProviderScope(
      overrides: [designVideosProvider.overrideWith((ref) async => _index)],
      child: MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => got = await showModalBottomSheet<ShareChoice>(
                context: c,
                isScrollControlled: true,
                builder: (_) => PriceModeSheet(photos: [for (final d in designs) _photo(d)])),
            child: const Text('go'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    return () => got;
  }

  Finder k(String key) => find.byKey(ValueKey(key));

  testWidgets('photos only stays as it was', (t) async {
    final got = await open(t, ['1444']);
    expect(t.getCenter(k('share-mode-order')).dy, lessThan(t.getCenter(k('share-mode-order-videos')).dy));
    await t.tap(k('share-mode-order'));
    await t.pumpAndSettle();
    expect(got()!.mode, PriceMode.order);
    expect(got()!.videos, isEmpty);
  });

  testWidgets('photos & videos', (t) async {
    final got = await open(t, ['1444 (A)', '1444 (B)', '99']);
    await t.tap(k('share-mode-order-videos'));
    await t.pumpAndSettle();
    expect(got()!.mode, PriceMode.order);
    expect(got()!.videos, [['v/1444-A.mp4'], [], []]);
  });

  testWidgets('margin with the tick sends the videos, without it not', (t) async {
    var got = await open(t, ['1444']);
    await t.tap(k('share-mode-margin'));
    await t.pumpAndSettle();
    expect(got()!.videos, isEmpty);
    got = await open(t, ['1444']);
    await t.tap(k('share-videos-too'));
    await t.pump();
    await t.tap(k('share-mode-margin'));
    await t.pumpAndSettle();
    expect(got()!.mode, PriceMode.margin);
    expect(got()!.videos, [['v/1444.mp4']]);
  });

  testWidgets('no video yet: said so, the line cannot be tapped', (t) async {
    final got = await open(t, ['99']);
    expect(k('share-videos-too'), findsNothing);
    await t.tap(k('share-mode-order-videos'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(got(), isNull);
    expect(k('share-mode-order'), findsOneWidget);
  });
}
