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

/// Owner 19-Dec-2026: a video posted just now must show without closing the
/// app. Every design that is opened asks for the list again when it is more
/// than 2 minutes old; the buttons stay as they are until the new one is in.
DateTime _videosAt = DateTime.now();
void refreshDesignVideos(WidgetRef ref) {
  if (DateTime.now().difference(_videosAt) < const Duration(minutes: 2)) return;
  _videosAt = DateTime.now();
  ref.invalidate(designVideosProvider);
}

/// The last list that arrived: kept when a later download fails.
final Map<String, Map<String, List<String>>> _lastIndex = {};

Future<Map<String, List<String>>> _mediaIndex(Ref ref, String file) async {
  try {
    final r = await withRegionFallback(Dio()).get<String>('$kDataBase/app/$file?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
        options: Options(responseType: ResponseType.plain, receiveTimeout: const Duration(seconds: 15)));
    return _lastIndex[file] = mediaIndexFrom(r.data);
  } catch (_) {
    // 20-Nov: one failed download meant no modelling photos until the app was restarted
    final t = Timer(const Duration(seconds: 60), ref.invalidateSelf);
    ref.onDispose(t.cancel);
    return _lastIndex[file] ?? const {};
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

/// The videos to send along with each photo (same order as [designs]): each
/// photo its own video, a link only once.
List<List<String>> videosToShare(Map<String, List<String>>? all, List<String?> designs) {
  final seen = <String>{};
  return [
    for (final d in designs) [for (final u in videosOf(all, d)) if (seen.add(u)) u],
  ];
}

/// The name a photo's video is kept under: the photo's file name without the
/// extension ("7166 (A).jpg" -> "7166 (A)"). A DAILY UPDATE card not synced yet
/// carries only the bare number as its design, its file name is still right.
String videoNameOf(String filename, String? design) {
  final dot = filename.lastIndexOf('.');
  final stem = (dot > 0 ? filename.substring(0, dot) : filename).trim();
  return stem.isEmpty ? (design ?? '') : stem;
}

/// Owner 22-Dec-2026: "one video only, the one that matches the photo, same to
/// same". The shop names every video after its own photo (7166 (A).mp4 for
/// 7166 (A).jpg), so a design shows ITS video only - never the video of
/// another photo of the same number (no fall back to "7166" as for modelling
/// photos).
List<String> videosOf(Map<String, List<String>>? all, String? design) {
  if (all == null || design == null) return const [];
  final k = modelKey(design);
  return k.isEmpty ? const [] : (all[k] ?? const []);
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
