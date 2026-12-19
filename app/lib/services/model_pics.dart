import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config.dart';
import 'region_fallback.dart';

/// Owner 26-Oct: modelling photos (the 12 X 18 printing files, published by
/// the shop PC as app/model.json → {design no.: ["model/5938.jpg", …]}).
final modelPicsProvider = FutureProvider<Map<String, List<String>>>((ref) => _mediaIndex(ref, 'model.json'));

/// Owner 19-Dec-2026: the designs' videos (the ones posted in Colour wise
/// Design), same shape: app/video.json → {design no.: ["video/7238.mp4?v=…"]}.
final designVideosProvider = FutureProvider<Map<String, List<String>>>((ref) => _mediaIndex(ref, 'video.json'));

Future<Map<String, List<String>>> _mediaIndex(Ref ref, String file) async {
  try {
    final r = await withRegionFallback(Dio()).get<String>('$kDataBase/app/$file?t=${DateTime.now().millisecondsSinceEpoch ~/ 1800000}',
        options: Options(responseType: ResponseType.plain, receiveTimeout: const Duration(seconds: 15)));
    return mediaIndexFrom(r.data);
  } catch (_) {
    // 20-Nov: one failed download meant no modelling photos until the app was restarted
    final t = Timer(const Duration(seconds: 60), ref.invalidateSelf);
    ref.onDispose(t.cancel);
    return const {};
  }
}

/// {"m": {"5938": ["model/5938.jpg"]}} → design no. → full links.
Map<String, List<String>> mediaIndexFrom(String? body) {
  final j = jsonDecode(body ?? '{}') as Map<String, dynamic>;
  final m = (j['m'] as Map?) ?? const {};
  return {
    for (final e in m.entries)
      '${e.key}'.toUpperCase(): [for (final x in (e.value as List? ?? const [])) '$kDataBase/app/$x'],
  };
}

/// Same key the shop uses: letters + digits of the design number ("N10022", "5938").
String modelKey(String? design) => (design ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Owner 26-Oct: "1444 (A)" is design 1444 — the bracket is not part of the
/// number. Exact key first ("1444A", when such a photo exists), then the
/// number before the bracket / space / dash, then the leading digits.
List<String> modelPicsOf(Map<String, List<String>>? all, String? design) {
  if (all == null || all.isEmpty || design == null) return const [];
  final d = design.toUpperCase().trim();
  final keys = <String>{
    modelKey(d),
    modelKey(d.replaceAll(RegExp(r'\(.*?\)'), '')),
    modelKey(d.split(RegExp(r'[\s(\-/]')).first),
    RegExp(r'^[A-Z]*\d+').stringMatch(modelKey(d)) ?? '',
  };
  for (final k in keys) {
    final v = k.isEmpty ? null : all[k];
    if (v != null && v.isNotEmpty) return v;
  }
  return const [];
}
