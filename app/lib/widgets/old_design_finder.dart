import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:catalog_app/widgets/caps_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n.dart';
import '../providers/providers.dart';
import '../services/drive_urls.dart';
import '../services/old_designs.dart';
import '../services/photo_freshness.dart' show photoCacheManager;
import '../services/pieces_service.dart';
import '../screens/pick_screen.dart' show pickNavIds;

/// Owner 7-Dec-2026: "Design not in app?" at the very bottom of MY CART, under all the photos —
/// the customer should not have to press ORDER NOW to find it.
///
/// Same look-up as the box on the order screen (owner 21-Nov-2026): type the design number -> its
/// photos from the shop's full photo set -> tap one -> select colours / pieces like any design ->
/// DONE puts it in the cart (a PRE ORDER, ready in 2-3 weeks). A design that IS in the app is ready
/// goods: OPEN takes the customer to it. No photo at all: the order screen's box takes the design
/// number + quantity by hand (those rows belong to the order).
class OldDesignFinder extends ConsumerStatefulWidget {
  /// Owner 7-Dec-2026 (2nd word): the cart's NOT IN APP box opens this in a sheet with the keyboard up.
  final bool autofocus;

  /// Owner 7-Dec-2026 (customer delight): the SEARCH screen drives this box with what the customer
  /// typed there. When set, the box's own number field and SHOW PHOTO button are hidden; the
  /// design is looked up after the same 900 ms pause, again whenever [query] changes.
  final String? query;

  /// false: do not read the saree layouts of the first photos ahead (the select screen reads its
  /// own when one opens) — the SEARCH screen looks up as the customer types.
  final bool prefetch;

  const OldDesignFinder({super.key, this.autofocus = false, this.query, this.prefetch = true});

  @override
  ConsumerState<OldDesignFinder> createState() => _OldDesignFinderState();
}

class _OldDesignFinderState extends ConsumerState<OldDesignFinder> {
  final _find = TextEditingController();
  Timer? _timer;
  int _seq = 0; // only the newest look-up may show its result
  bool _busy = false;
  List<String> _ids = const []; // photos of the typed design (shop's full photo set)
  List<String> _inAppIds = const []; // the typed design IS in the app: its photos there
  String _key = '';
  String? _msg;
  bool _failed = false; // the last look-up could not reach the photo list
  final _resultKey = GlobalKey(); // brought into view above the keyboard

  @override
  void initState() {
    super.initState();
    final q = widget.query;
    if (q != null) {
      _find.text = q;
      _typed(q);
    }
  }

  @override
  void didUpdateWidget(covariant OldDesignFinder old) {
    super.didUpdateWidget(old);
    final q = widget.query;
    if (q == null || (old.query != null && OldDesigns.keyOf(q) == OldDesigns.keyOf(old.query!))) return;
    // Owner 7-Dec-2026 (customer delight): a new search text -> the old design's photos go and the
    // new one is looked up after the pause; a look-up still running for the old text is dropped.
    _seq++;
    _busy = false;
    _failed = false;
    _ids = const [];
    _inAppIds = const [];
    _key = '';
    _msg = null;
    _find.text = q;
    _typed(q);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _find.dispose();
    super.dispose();
  }

  /// Typing the number shows the photo by itself; the button / keyboard search key at once.
  void _typed(String v) {
    _timer?.cancel();
    if (OldDesigns.keyOf(v).length < 3) return;
    _timer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) _lookUp(typing: true);
    });
  }

  Future<void> _lookUp({bool typing = false}) async {
    _timer?.cancel();
    if (!typing) FocusScope.of(context).unfocus();
    final key = OldDesigns.keyOf(_find.text);
    if (key.isEmpty) return;
    final seq = ++_seq;
    setState(() => _busy = true);
    // A design that IS in the app is ready goods — it is selected there, not here.
    final base = OldDesigns.baseOf(key);
    final inApp = [
      for (final p in ref.read(catalogPhotosProvider))
        if (OldDesigns.catalogKey(p.designNumber ?? p.filename) == base) p.id,
    ];
    var ids = const <String>[];
    var failed = false;
    if (inApp.isEmpty) {
      try {
        ids = await OldDesigns.idsFor(ref.read(dioProvider), key);
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted || seq != _seq) return;
    if (ids.isNotEmpty) ref.read(oldPhotosProvider.notifier).show(ids);
    // their saree layouts are read now (cloud, once per photo), so SET works the moment one opens
    // (Owner 7-Dec-2026 (customer delight): not from the SEARCH screen — prefetch false there)
    if (widget.prefetch) {
      for (final id in ids.take(4)) {
        // ignore: unawaited_futures
        ref.read(piecesProvider.notifier).ensureOld(id);
      }
    }
    final driven = widget.query != null;
    setState(() {
      _busy = false;
      _failed = failed;
      _key = key;
      _inAppIds = inApp;
      _ids = ids;
      if (inApp.isNotEmpty) {
        _msg = t('Design $key is in the app — it is ready. Tap OPEN and select it there.',
            'डिज़ाइन $key ऐप में है — तैयार है। OPEN दबाकर वहीं से चुनें।');
      } else if (ids.isNotEmpty) {
        _msg = t('Tap the photo, select colours / pieces and press DONE — it is added to your cart.',
            'फ़ोटो दबाएँ, रंग / पीस चुनें और DONE दबाएँ — कार्ट में जुड़ जाएगा।');
      } else if (failed && driven) {
        _msg = t('Could not load the photo — check the internet and tap TRY AGAIN.',
            'फ़ोटो नहीं खुली — इंटरनेट देखें और फिर से कोशिश करें दबाएँ।');
      } else if (failed) {
        _msg = t('Could not load the photo — check the internet and tap SHOW PHOTO.',
            'फ़ोटो नहीं खुली — इंटरनेट देखें और SHOW PHOTO दबाएँ।');
      } else if (driven) {
        _msg = t('No photo of design $key. You can still order it: in MY CART tap ORDER NOW and write its number and quantity in "Design not in app?".',
            'डिज़ाइन $key की फ़ोटो नहीं मिली। फिर भी मँगा सकते हैं: MY CART में ऑर्डर करें दबाएँ और "डिज़ाइन ऐप में नहीं है?" में नंबर और कितना चाहिए लिखें।');
      } else if (typing) {
        _msg = t('No photo of design $key.', 'डिज़ाइन $key की फ़ोटो नहीं मिली।');
      } else {
        _msg = t('No photo of design $key. You can still order it: tap ORDER NOW and write its number and quantity in "Design not in app?".',
            'डिज़ाइन $key की फ़ोटो नहीं मिली। फिर भी मँगा सकते हैं: ऑर्डर करें दबाएँ और "डिज़ाइन ऐप में नहीं है?" में नंबर और कितना चाहिए लिखें।');
      }
    });
    if (ids.isNotEmpty || inApp.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _resultKey.currentContext;
        if (!mounted || c == null) return;
        // ignore: discarded_futures
        Scrollable.ensureVisible(c,
            duration: const Duration(milliseconds: 250), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      });
    }
  }

  void _pick(String id) {
    ref.read(oldPhotosProvider.notifier).show(_ids);
    pickNavIds = _ids; // ◀ / ▶ in the select screen walk this design's photos
    context.push('/pick/${Uri.encodeComponent(id)}');
  }

  @override
  Widget build(BuildContext context) {
    final inCart = ref.watch(favoritesProvider);
    // Owner 7-Dec-2026 (customer delight): driven by the SEARCH screen's text -> no field / button of
    // its own, and its own key names so the cart's box keeps its keys.
    final driven = widget.query != null;
    final kp = driven ? 'search' : 'cart';
    return Container(
      key: ValueKey('$kp-old-designs-box'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE0C98A)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (driven && (_busy || _msg == null))
          Row(children: [
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  t('Looking for the photo of design ${OldDesigns.keyOf(widget.query!)}…',
                      'डिज़ाइन ${OldDesigns.keyOf(widget.query!)} की फ़ोटो ढूँढ रहे हैं…'),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.black87)),
            ),
          ]),
        if (!driven) ...[
          UText(t('Design not in app?', 'डिज़ाइन ऐप में नहीं है?'),
              style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.8, fontSize: 13)),
          const SizedBox(height: 2),
          Text(
              t('That design is not ready right now. If you still want to order it, type its number here — '
                      'the goods will be ready in 2 to 3 weeks.',
                  'वह डिज़ाइन अभी तैयार नहीं है। फिर भी ऑर्डर देना चाहते हैं तो उसका नंबर यहाँ लिखें — '
                      'माल 2 से 3 हफ़्ते में निकलेगा।'),
              style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('cart-old-find'),
                controller: _find,
                autofocus: widget.autofocus,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.search,
                inputFormatters: [LengthLimitingTextInputFormatter(24)],
                decoration: InputDecoration(
                  labelText: t('Design no.', 'डिज़ाइन नं.'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: _typed,
                onSubmitted: (_) => _lookUp(),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const ValueKey('cart-old-find-btn'),
                onPressed: _busy ? null : () => _lookUp(),
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                    : Text(t('SHOW PHOTO', 'फ़ोटो दिखाएँ'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ],
        if (_msg != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_msg!,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _ids.isNotEmpty || _inAppIds.isNotEmpty ? const Color(0xFF1B5E20) : const Color(0xFF8A4B00))),
          ),
        if (driven && _failed && !_busy)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('search-old-retry'),
              onPressed: () => _lookUp(typing: true),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(t('TRY AGAIN', 'फिर से कोशिश करें')),
            ),
          ),
        if (_inAppIds.isNotEmpty)
          Align(
            key: _resultKey,
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('$kp-old-open'),
              onPressed: () => context.push('/photo/${Uri.encodeComponent(_inAppIds.first)}', extra: _inAppIds),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(t('OPEN design $_key', 'डिज़ाइन $_key खोलें')),
            ),
          ),
        if (_ids.isNotEmpty)
          Padding(
            key: _resultKey,
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              height: 190,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _ids.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final id = _ids[i];
                  final added = inCart.contains(id);
                  return GestureDetector(
                    key: ValueKey('$kp-old-photo-$i'),
                    onTap: () => _pick(id),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 127,
                        child: Stack(fit: StackFit.expand, children: [
                          CachedNetworkImage(
                            imageUrl: DriveUrls.thumbnail(id),
                            cacheManager: photoCacheManager,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => const ColoredBox(color: Color(0xFFEDE6D6)),
                            errorWidget: (_, __, ___) =>
                                const ColoredBox(color: Color(0xFFEDE6D6), child: Icon(Icons.broken_image_outlined)),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              color: added ? const Color(0xFF1B8E3A) : Colors.black87,
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              alignment: Alignment.center,
                              child: Text(
                                  added
                                      ? t('✓ IN CART', '✓ कार्ट में')
                                      : driven
                                          ? t('PRE ORDER', 'प्री ऑर्डर')
                                          : t('SELECT', 'चुनें'),
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ]),
    );
  }
}
