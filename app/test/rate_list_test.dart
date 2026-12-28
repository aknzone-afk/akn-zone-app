// 28-Dec-2026 — the rate list comes from our own cloud, with this phone's own key;
// the older address is only the reserve, and nothing crashes when neither answers.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:catalog_app/services/catalog_service.dart';
import 'package:catalog_app/services/region_fallback.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _delhi = 'asia-south2-akn-chat-a7dd8.cloudfunctions.net';
const _mumbai = 'asia-south1-akn-chat-a7dd8.cloudfunctions.net';
const _pages = 'aknzone-afk.github.io';
const _key = 'abcdefabcdefabcdefabcdefabcdefab';

class _Net implements HttpClientAdapter {
  _Net(this.answer);
  final FutureOr<ResponseBody> Function(RequestOptions o) answer;
  final asked = <({String host, String path, bool key})>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    asked.add((host: o.uri.host, path: o.uri.path, key: o.headers['x-dev-key'] == _key));
    return answer(o);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int code = 200]) => ResponseBody.fromString(jsonEncode(body), code, headers: {
      Headers.contentTypeHeader: ['application/json']
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'account_devkey_v1': _key}));

  (Dio, _Net) phone(FutureOr<ResponseBody> Function(RequestOptions) answer) {
    final net = _Net(answer);
    return (withRegionFallback(Dio()..httpClientAdapter = net), net);
  }

  test("our cloud is asked first, with this phone's key; the older address is left alone", () async {
    final (dio, net) = phone((o) => _json({
          'v': 1,
          'p': {'photoA': 1650, 'photoB': 1060, 'zero': 0, 'text': '900'}
        }));
    expect(await CatalogService.fetchRates(dio), {'photoA': 1650, 'photoB': 1060});
    expect(net.asked, [(host: _delhi, path: '/rateList', key: true)]);
  });

  test('Delhi busy: Mumbai gives the list, still with the key', () async {
    final (dio, net) = phone((o) => o.uri.host == _delhi
        ? _json({'ok': false}, 503)
        : _json({
            'p': {'photoA': 1650}
          }));
    expect(await CatalogService.fetchRates(dio), {'photoA': 1650});
    expect(net.asked, [(host: _delhi, path: '/rateList', key: true), (host: _mumbai, path: '/rateList', key: true)]);
  });

  test('refused by the cloud: the older address is asked, and never sees the key', () async {
    final (dio, net) = phone((o) => o.uri.path == '/rateList'
        ? _json({'ok': false}, 403)
        : _json({
            'p': {'photoA': 900}
          }));
    expect(await CatalogService.fetchRates(dio), {'photoA': 900});
    expect(net.asked, [
      (host: _delhi, path: '/rateList', key: true),
      (host: _pages, path: '/akn-zone-data/app/prices.json', key: false),
    ]);
  });

  test('an empty list from the cloud does not wipe out the reserve', () async {
    final (dio, _) = phone((o) => o.uri.path == '/rateList'
        ? _json({'p': <String, int>{}})
        : _json({
            'p': {'photoA': 900}
          }));
    expect(await CatalogService.fetchRates(dio), {'photoA': 900});
  });

  test('the cloud never answers: the older address after 6 seconds', () async {
    final (dio, _) = phone((o) => o.uri.path == '/rateList'
        ? Completer<ResponseBody>().future
        : _json({
            'p': {'photoA': 900}
          }));
    final clock = Stopwatch()..start();
    expect(await CatalogService.fetchRates(dio), {'photoA': 900});
    expect(clock.elapsed.inSeconds, inInclusiveRange(5, 9));
  });

  test('older address closed as well: a plain error for the caller, which keeps the rates it has', () async {
    final (dio, net) = phone((o) => _json({'ok': false}, o.uri.path == '/rateList' ? 403 : 404));
    await expectLater(CatalogService.fetchRates(dio), throwsA(isA<DioException>()));
    expect(net.asked, hasLength(2));
  });
}
