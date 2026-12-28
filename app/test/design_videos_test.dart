import 'package:catalog_app/config.dart';
import 'package:catalog_app/services/model_pics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final v = mediaIndexFrom('{"v":1,"m":{"6565":["video/6565.mp4?v=9"],"7166A":["video/7166-A.mp4?v=3"],'
      '"T5612":["video/T56-12.mp4?v=4"],"n10022":["video/N10022.mp4?v=1"]}}');

  test('a design finds its own video', () {
    expect(videosOf(v, '6565'), ['$kDataBase/app/video/6565.mp4?v=9']);
    expect(videosOf(v, '7166 (A)'), ['$kDataBase/app/video/7166-A.mp4?v=3']);
    expect(videosOf(v, 'T56 (12)'), ['$kDataBase/app/video/T56-12.mp4?v=4']);
    expect(videosOf(v, 'n10022').length, 1);
  });

  test('owner 22-Dec: another photo of the same number never shows that video', () {
    expect(videosOf(v, '6565 (A)'), isEmpty);
    expect(videosOf(v, '7166'), isEmpty);
    expect(videosOf(v, '7166 (B)'), isEmpty);
    expect(videosOf(v, 'T56 (2)'), isEmpty);
  });

  test('a feed card not synced yet (design "7166", file "7166 (A).jpg") finds ITS video', () {
    expect(videoNameOf('7166 (A).jpg', '7166'), '7166 (A)');
    expect(videosOf(v, videoNameOf('7166 (A).jpg', '7166')), ['$kDataBase/app/video/7166-A.mp4?v=3']);
    expect(videoNameOf('6565.jpeg', '6565'), '6565');
    expect(videoNameOf('', '6565'), '6565');
  });

  test('a design without a video, or no number, gets none', () {
    expect(videosOf(v, '656'), isEmpty);
    expect(videosOf(v, '65651'), isEmpty);
    expect(videosOf(v, null), isEmpty);
    expect(videosOf(v, ' '), isEmpty);
    expect(videosOf(mediaIndexFrom('{}'), '6565'), isEmpty);
    expect(videosOf(mediaIndexFrom(null), '6565'), isEmpty);
  });
}
