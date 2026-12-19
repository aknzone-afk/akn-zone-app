import 'package:catalog_app/config.dart';
import 'package:catalog_app/services/model_pics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final v = mediaIndexFrom('{"v":1,"m":{"6565":["video/6565.mp4?v=9"],"n10022":["video/N10022.mp4?v=1","video/N10022-A.mp4?v=2"]}}');

  test('a design finds its video, also as a (A) variant', () {
    expect(modelPicsOf(v, '6565'), ['$kDataBase/app/video/6565.mp4?v=9']);
    expect(modelPicsOf(v, '6565 (A)'), ['$kDataBase/app/video/6565.mp4?v=9']);
    expect(modelPicsOf(v, 'n10022').length, 2);
  });

  test('a design without a video, or no number, gets none', () {
    expect(modelPicsOf(v, '656'), isEmpty);
    expect(modelPicsOf(v, '65651'), isEmpty);
    expect(modelPicsOf(v, null), isEmpty);
    expect(modelPicsOf(mediaIndexFrom('{}'), '6565'), isEmpty);
    expect(modelPicsOf(mediaIndexFrom(null), '6565'), isEmpty);
  });
}
