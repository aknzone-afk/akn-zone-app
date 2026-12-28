import 'package:catalog_app/widgets/caps_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../models/photo.dart';
import '../providers/providers.dart';
import '../screens/manual_price_screen.dart';
import '../services/model_pics.dart';
import '../services/whatsapp_share.dart';

// Owner 7-Dec-2026 (customer delight): SHARE TO MY CUSTOMERS from any selection
// (DAILY UPDATE, folders, search) — not only from the cart. The price-mode sheet,
// the margin dialog and the whole share flow moved here from favorites_screen.dart,
// so the cart's Share and the selection bar's Share run the very same code. The
// last margin % and GST tick are remembered on the phone. Only the price on a
// photo is ever changed — the logo and the design number are never touched.

/// What to do with the photos when the customer taps Share.
enum PriceMode { order, margin, manual }

/// Margin mode reads the price on every photo, so a selection shares at most
/// this many photos with a margin at a time.
const int kShareMarginMaxPhotos = 30;

/// SharedPreferences key for the last margin: "<percent>|<1 = GST ticked>".
const String kShareMarginKey = 'share_margin_v1';

/// The margin % and GST tick used last time (0 / false when never used).
({double percent, bool gst}) loadShareMargin(SharedPreferences prefs) {
  final raw = prefs.getString(kShareMarginKey) ?? '';
  final parts = raw.split('|');
  final pct = double.tryParse(parts.first.trim()) ?? 0.0;
  final gst = parts.length > 1 && parts[1].trim() == '1';
  return (percent: (pct.isFinite && pct > 0) ? pct : 0.0, gst: gst);
}

Future<void> saveShareMargin(
    SharedPreferences prefs, double percent, bool gst) async {
  await prefs.setString(kShareMarginKey, '$percent|${gst ? 1 : 0}');
}

/// Runs the whole share flow for [photos]: price-mode sheet → margin dialog /
/// manual prices → WhatsApp (direct, or the system share sheet).
///
/// [marginMaxPhotos]: when set and more photos than this are shared in margin
/// mode, a snackbar asks the customer to select fewer (the cart passes null).
/// [onBusy] is called with true while the pictures are being built and sent.
Future<void> shareDesigns(
  BuildContext context, {
  required List<Photo> photos,
  int? marginMaxPhotos,
  void Function(bool busy)? onBusy,
}) async {
  if (photos.isEmpty) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final prefs = container.read(sharedPreferencesProvider);

  // Step 1 — choose how to price the photos before sharing.
  // Owner 19-Dec-2026: photos only, or photos & videos.
  final choice = await showModalBottomSheet<ShareChoice>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PriceModeSheet(photos: photos),
  );
  if (choice == null || !context.mounted) return;
  final mode = choice.mode;

  double markupPercent = 0;
  double gstPercent = 0;
  Map<String, int>? manualPrices;

  if (mode == PriceMode.margin) {
    final n = photos.length;
    if (marginMaxPhotos != null && n > marginMaxPhotos) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: UText(t(
            'To add your margin, select $marginMaxPhotos designs or fewer (you selected $n).',
            'मार्जिन जोड़ने के लिए $marginMaxPhotos या कम डिज़ाइन चुनें (आपने $n चुने हैं)।')),
      ));
      return;
    }
    // Custom margin %, optionally + 5% GST on top — pre-filled with the last one.
    final last = loadShareMargin(prefs);
    final res = await showDialog<({double percent, double gstPercent})>(
      context: context,
      builder: (_) =>
          MarkupDialog(initialPercent: last.percent, initialGst: last.gst),
    );
    if (res == null || !context.mounted) return;
    markupPercent = res.percent;
    gstPercent = res.gstPercent;
    await saveShareMargin(prefs, res.percent, res.gstPercent > 0);
    if (!context.mounted) return;
  } else if (mode == PriceMode.manual) {
    // A screen to type each price by hand.
    final prices = await Navigator.of(context).push<Map<String, int>>(
      MaterialPageRoute(
        builder: (_) => ManualPriceScreen(photos: photos),
      ),
    );
    if (prices == null || !context.mounted) return;
    manualPrices = prices;
  }
  // mode == order → share at original prices, nothing to change.

  // Owner 12-Oct: no "Pictures / One PDF" choice — straight to the share
  // sheet with the pictures.
  onBusy?.call(true);
  try {
    await WhatsAppShare.shareDirectly(
      context: context,
      photos: photos,
      editService: container.read(editServiceProvider),
      dio: container.read(dioProvider),
      // No caption — images only, so nothing is forwarded along with them.
      message: null,
      markupPercent: markupPercent,
      gstPercent: gstPercent,
      manualPrices: manualPrices,
      asPdf: false,
      videos: choice.videos,
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: UText(t('Share failed: $e', 'शेयर नहीं हुआ: $e'))),
      );
    }
  } finally {
    onBusy?.call(false);
  }
}

/// How to price, and the videos to send with each photo (empty = photos only).
typedef ShareChoice = ({PriceMode mode, List<List<String>> videos});

/// Bottom sheet offering the order + pricing paths after the user taps Share.
class PriceModeSheet extends ConsumerStatefulWidget {
  final List<Photo> photos;
  const PriceModeSheet({super.key, required this.photos});

  @override
  ConsumerState<PriceModeSheet> createState() => _PriceModeSheetState();
}

class _PriceModeSheetState extends ConsumerState<PriceModeSheet> {
  bool _withVideos = false; // the tick for the margin / manual ways

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refreshDesignVideos(ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final videos = videosToShare(ref.watch(designVideosProvider).valueOrNull,
        [for (final p in widget.photos) videoNameOf(p.filename, p.designNumber)]);
    final n = videos.fold<int>(0, (a, v) => a + v.length);
    void pick(PriceMode mode, bool withVideos) =>
        Navigator.pop<ShareChoice>(context, (mode: mode, videos: withVideos && n > 0 ? videos : const []));
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 16),
            UText(t('Send these designs', 'ये डिज़ाइन भेजें'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ListTile(
              key: const ValueKey('share-mode-order'),
              leading: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
              title: UText(t('Send photos on WhatsApp', 'WhatsApp पर फ़ोटो भेजें')),
              onTap: () => pick(PriceMode.order, false),
            ),
            // Owner 19-Dec-2026: "photos & videos" right under the photos.
            ListTile(
              key: const ValueKey('share-mode-order-videos'),
              enabled: n > 0,
              leading: Icon(Icons.video_library_rounded, color: n > 0 ? const Color(0xFF25D366) : null),
              title: UText(t('Send photos & videos on WhatsApp', 'WhatsApp पर फ़ोटो और वीडियो भेजें')),
              subtitle: UText(n == 0
                  ? t('No video of these designs yet', 'इन डिज़ाइन का वीडियो अभी नहीं है')
                  : t('$n video${n == 1 ? '' : 's'} · about ${n * 4} MB', '$n वीडियो · लगभग ${n * 4} MB')),
              onTap: () => pick(PriceMode.order, true),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: UText(
                  t('SEND TO YOUR CUSTOMERS', 'अपने ग्राहकों को भेजें'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (n > 0)
              CheckboxListTile(
                key: const ValueKey('share-videos-too'),
                value: _withVideos,
                onChanged: (v) => setState(() => _withVideos = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: UText(t('Send the videos too ($n)', 'वीडियो भी भेजें ($n)')),
                subtitle: UText(t('No price is shown in the videos', 'वीडियो में रेट नहीं दिखता')),
              ),
            ListTile(
              key: const ValueKey('share-mode-margin'),
              leading: const Icon(Icons.percent_rounded),
              title: UText(t('Add a margin %', 'अपना मार्जिन % जोड़ें')),
              subtitle: UText(t('Raise every price by the same percentage',
                  'हर रेट उतने ही % से बढ़ाएँ')),
              onTap: () => pick(PriceMode.margin, _withVideos),
            ),
            ListTile(
              key: const ValueKey('share-mode-manual'),
              leading: const Icon(Icons.edit_rounded),
              title: UText(t('Set each price manually', 'हर रेट खुद लिखें')),
              subtitle: UText(t('Type a custom price for every design',
                  'हर डिज़ाइन का अपना रेट टाइप करें')),
              onTap: () => pick(PriceMode.manual, _withVideos),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Asks the user for a margin percentage to add to every price before sending.
/// Returns:
///   • null  — user cancelled (don't send)
///   • >0    — add this % to every price and cover the printed price in place
/// [initialPercent] / [initialGst] pre-fill the last margin used.
class MarkupDialog extends StatefulWidget {
  const MarkupDialog(
      {super.key, this.initialPercent = 0.0, this.initialGst = false});

  final double initialPercent;
  final bool initialGst;

  @override
  State<MarkupDialog> createState() => _MarkupDialogState();
}

class _MarkupDialogState extends State<MarkupDialog> {
  final _ctrl = TextEditingController();
  double _value = 0;
  bool _gst = false;

  static String _fmt(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    _gst = widget.initialGst;
    final p = widget.initialPercent;
    if (p > 0) {
      _value = p;
      final s = _fmt(p);
      // Selected, so typing a new number replaces the remembered one.
      _ctrl.value = TextEditingValue(
        text: s,
        selection: TextSelection(baseOffset: 0, extentOffset: s.length),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: UText(t('Add your margin', 'अपना मार्जिन जोड़ें')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UText(
            t(
                'Raise every price by this %. The new price replaces the one '
                    'printed on each photo, so the buyer won’t see the original.',
                'हर रेट इतने % से बढ़ेगा। नया रेट हर फ़ोटो पर छपे रेट की जगह '
                    'लिखा जाएगा, ग्राहक को असली रेट नहीं दिखेगा।'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('share-margin-field'),
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: t('Margin %', 'मार्जिन %'),
              suffixText: '%',
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            onChanged: (s) {
              final v = double.tryParse(s.trim());
              setState(() =>
                  _value = (v == null || !v.isFinite || v < 0) ? 0.0 : v);
            },
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            key: const ValueKey('share-margin-gst'),
            value: _gst,
            onChanged: (v) => setState(() => _gst = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            title: UText(t('Add GST (5%)', 'GST (5%) जोड़ें')),
            subtitle: UText(
              t('Adds 5% on top of the marked-up price',
                  'बढ़े हुए रेट पर 5% और जोड़ता है'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('share-margin-cancel'),
          onPressed: () => Navigator.pop(context), // null = cancel
          child: UText(t('Cancel', 'रद्द करें')),
        ),
        FilledButton.icon(
          key: const ValueKey('share-margin-send'),
          onPressed: _value > 0
              ? () => Navigator.pop(
                  context, (percent: _value, gstPercent: _gst ? 5.0 : 0.0))
              : null,
          icon: const Icon(Icons.send_rounded, size: 18),
          label: UText(_value > 0
              ? t('Send +${_fmt(_value)}%${_gst ? ' +GST' : ''}',
                  'भेजें +${_fmt(_value)}%${_gst ? ' +GST' : ''}')
              : t('Send', 'भेजें')),
        ),
      ],
    );
  }
}
