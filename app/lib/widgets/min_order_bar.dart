import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n.dart';

import '../config.dart';
import '../providers/providers.dart' show favoritesProvider;
import '../services/drive_urls.dart';

/// Progress towards the ₹30,000 minimum order, with the amount reached so far
/// (owner, 11-Oct-2026: show "₹12,000 / ₹30,000").
class MinOrderBar extends ConsumerWidget {
  final double progress;
  final bool below;
  final bool compact;

  /// Value reached so far (Σ price × pieces) — shown as "₹12,000 / ₹30,000".
  final int amount;

  /// Open add-on window: "Adding to your parcel …" instead of the minimum.
  final String? addOnTo;
  final String? addOnUntil;
  const MinOrderBar({
    super.key,
    required this.progress,
    required this.below,
    required this.amount,
    this.compact = false,
    this.addOnTo,
    this.addOnUntil,
  });

  static String get minLabel => _rupees(kMinOrderValue);

  static String _rupees(int v) {
    final s = v.toString();
    if (s.length <= 3) return '₹$s';
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '₹${parts.join(',')},$last3';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    // Owner 7-Dec-2026 (customer delight): a not-in-app design (PRE ORDER) has no printed price,
    // so it does not move the bar — one small line says why (only when the cart holds one).
    final pre = ref.watch(favoritesProvider.select((s) => s.any(DriveUrls.isOld)));
    Widget preNote(TextAlign align) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            t('Pre order designs: the shop tells the price — not counted in $minLabel',
                'प्री ऑर्डर डिज़ाइन: कीमत दुकान बताएगी — $minLabel में नहीं गिने जाते'),
            key: const ValueKey('min-order-pre-note'),
            textAlign: align,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        );
    if (addOnTo != null) {
      const g = Color(0xFF2E7D32);
      // Owner 7-Dec-2026 (customer delight): callers pass "today 3:00 PM (1 of 2 add-ons left)"
      // in English — the Hindi sentence gets it in Hindi too.
      final hiUntil = (addOnUntil ?? 'कल')
          .replaceFirst('today', 'आज')
          .replaceFirst('tomorrow', 'कल')
          .replaceFirstMapped(RegExp(r'\((\d+) of (\d+) add-ons left\)'),
              (m) => '(${m[2]} में से ${m[1]} बार बाकी)');
      return Container(
        width: double.infinity,
        padding: EdgeInsets.all(compact ? 8 : 12),
        decoration: BoxDecoration(
          color: g.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: g.withValues(alpha: 0.35)),
        ),
        // Owner 7-Dec-2026 (customer delight): the add-on sentence in the chosen language too.
        child: Text(
          t('➕ ADD IN $addOnTo — no minimum order till ${addOnUntil ?? 'tomorrow'}. You can add to this order at most 2 times within 24 hours.',
              '➕ $addOnTo में जोड़ें — $hiUntil तक कोई मिनिमम ऑर्डर नहीं। इस ऑर्डर में 24 घंटे में ज़्यादा से ज़्यादा 2 बार जोड़ सकते हैं।'),
          style: TextStyle(
              color: g, fontWeight: FontWeight.w700, fontSize: compact ? 12 : 13),
        ),
      );
    }
    const ok = Color(0xFF2E7D32);
    // Green ONLY when the value really reached the minimum (owner: it said
    // "reached" at ₹10,405 when a design had no readable price).
    final done = amount >= kMinOrderValue;
    // Owner: above ₹30,000 just show the amount — nothing else.
    if (done) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 10 : 14),
        decoration: BoxDecoration(
          color: ok.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: ok.withValues(alpha: 0.35)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            'Approx amount ${_rupees(amount)} + 5% GST',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: ok, fontWeight: FontWeight.w900, fontSize: compact ? 16 : 18),
          ),
          if (pre) preNote(TextAlign.center),
        ]),
      );
    }
    const unsure = false;
    final color = done ? ok : const Color(0xFFD32F2F); // red below ₹30,000
    return Container(
      padding: EdgeInsets.all(compact ? 8 : 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  done
                      ? t('✓ Minimum order $minLabel reached', '✓ कम से कम $minLabel पूरा हो गया')
                      : t('First complete $minLabel — select more designs', 'पहले $minLabel पूरा करें — और डिज़ाइन चुनें'),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: color,
                      fontSize: compact ? 12 : 13),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_rupees(amount)} / $minLabel',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontSize: compact ? 12 : 13),
              ),
            ],
          ),
          if (unsure) ...[
            const SizedBox(height: 4),
            Text(
              t('Some designs have no price — we will check the total.',
                  'कुछ डिज़ाइन की कीमत नहीं पढ़ी — कुल रकम हम जाँच लेंगे।'),
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
          if (!compact && !done && !unsure) ...[
            const SizedBox(height: 4),
            Text(
              t('Below $minLabel our billing computer cannot make a bill. Add more designs or increase pieces.',
                  '$minLabel से कम का बिल हमारे कंप्यूटर में नहीं बनता। और डिज़ाइन या पीस जोड़ें।'),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: done ? 1 : progress,
              minHeight: compact ? 5 : 7,
              color: color,
              backgroundColor: color.withValues(alpha: 0.15),
            ),
          ),
          if (pre) preNote(TextAlign.start),
        ],
      ),
    );
  }
}
