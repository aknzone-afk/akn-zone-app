import 'package:catalog_app/widgets/caps_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n.dart';

import '../models/photo.dart';
import '../providers/providers.dart';
import '../services/order_service.dart';
import '../services/marks_service.dart';
import '../services/picks_service.dart';
import '../services/pieces_service.dart';
import '../widgets/bar_button.dart';
import '../config.dart' show kMinOrderValue;
import '../services/stats_service.dart';
import '../widgets/hot_picks.dart';
import '../widgets/min_order_bar.dart';
import '../widgets/old_design_finder.dart';
import '../widgets/photo_grid.dart';
import '../widgets/share_designs.dart';

class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    Stats.step('cart_open'); // owner 27-Oct (3): funnel
  }

  /// ORDER NOW: blocked below ₹30,000 (owner: "first make it 30,000").
  void _orderNow(List<Photo> favPhotos) {
    // Owner 7-Dec-2026 (customer delight): one shared rule (OrderService.cartValue) for every
    // place that shows the cart's amount.
    final v = OrderService.cartValue(favPhotos,
        picks: ref.read(picksProvider),
        marks: ref.read(marksProvider),
        piecesFor: ref.read(piecesProvider.notifier).piecesFor);
    final parcel = OrderService.activeParcel(ref.read(sharedPreferencesProvider),
        mobile: OrderService.savedCustomer(ref.read(sharedPreferencesProvider))?.mobile);
    if (!v.below || parcel != null) {
      context.push('/order');
      return;
    }
    Stats.step('cart_blocked');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.block_rounded, color: Color(0xFFD32F2F), size: 44),
        title: Text(t('Minimum order ${MinOrderBar.minLabel}',
            'कम से कम ${MinOrderBar.minLabel} का ऑर्डर')),
        content: Text(t(
            'Your selection is ${OrderService.formatRupees(v.known)}. First complete ${MinOrderBar.minLabel} — select more designs or more pieces.',
            'आपका सिलेक्शन ${OrderService.formatRupees(v.known)} का है। पहले ${MinOrderBar.minLabel} पूरा करें — और डिज़ाइन या पीस चुनें।')),
        actions: [
          // Owner's LIVE TEST (TestFlight only): bill name "TEST …", token ₹5.
          if (false) // Owner 14-Oct: LIVE TEST removed — the app is live.
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                context.push('/order');
              },
              child: const Text('LIVE TEST (bill name TEST…)'),
            ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.go('/');
            },
            child: Text(t('Select more designs', 'और डिज़ाइन चुनें')),
          ),
        ],
      ),
    );
  }

  /// Owner 7-Dec-2026 (screenshot of the cart): a box between ORDER NOW and SHARE — search, with
  /// "NOT IN APP" written on it. It opens the same "Design not in app?" look-up in a sheet, so the
  /// customer never has to scroll to the bottom of the cart for it.
  Future<void> _openNotInApp() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: const SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: OldDesignFinder(key: ValueKey('cart-not-in-app-sheet'), autofocus: true),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: UText(t('Empty cart?', 'कार्ट खाली करें?')),
        content: UText(
            t('This removes every design from your cart. You cannot undo this.', 'कार्ट के सारे डिज़ाइन हट जाएँगे।')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: UText(t('Cancel', 'रद्द करें'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: UText(t('Clear', 'हटाएँ'))),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(favoritesProvider.notifier).clear();
    }
  }

  /// Owner 7-Dec-2026 (customer delight): the share flow (price mode → margin / manual →
  /// WhatsApp) now lives in widgets/share_designs.dart, so a selection anywhere in the app
  /// shares the same way. The cart works exactly as before (no 30-photo margin limit here).
  Future<void> _sendAll(List<Photo> favPhotos) async {
    if (_sending || favPhotos.isEmpty) return;
    await shareDesigns(
      context,
      photos: favPhotos,
      onBusy: (busy) {
        if (mounted) setState(() => _sending = busy);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final favs = ref.watch(favoritesProvider);
    final all = ref.watch(photosProvider);
    final favPhotos = all.where((p) => favs.contains(p.id)).toList();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      // Owner 11-Oct: no "CART · N DESIGN" title — two boxed buttons across.
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          Expanded(
              child: BarButton(
                  icon: Icons.receipt_long_outlined,
                  label: 'PAST ORDERS',
                  onTap: () => context.push('/orders'))),
          if (favPhotos.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(
                child: BarButton(
                    icon: Icons.delete_sweep_outlined,
                    label: 'CLEAR SELECTION',
                    color: const Color(0xFFC62828),
                    onTap: _confirmClear)),
          ],
        ]),
        actions: const [SizedBox(width: 12)],
      ),
      // Owner 7-Dec-2026: "Design not in app?" at the very bottom of the cart, under all the
      // photos — no need to press ORDER NOW to find it (it is still on the order screen too).
      body: favPhotos.isEmpty
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 32, 12, 24),
              child: Column(
                children: [
                  Icon(Icons.shopping_cart_outlined,
                      size: 56, color: scheme.outline),
                  const SizedBox(height: 12),
                  UText(t('Your cart is empty.', 'कार्ट खाली है।'),
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  UText(
                    t('Tap the cart icon on any photo to add it here.', 'किसी भी डिज़ाइन पर "सिलेक्ट करें" दबाएँ।'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 28),
                  const OldDesignFinder(),
                ],
              ),
            )
          : PhotoGrid(
              photos: favPhotos,
              removeMode: true,
              footer: const OldDesignFinder(),
            ),
      bottomNavigationBar: favPhotos.isEmpty
          ? null
          : Material(
              elevation: 8,
              color: scheme.surface,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Consumer(builder: (_, ref, __) {
                      // Pieces per design = sarees in its photo (counted on
                      // the shop PC); the order screen can change them.
                      ref.watch(piecesProvider);
                      final marks = ref.watch(marksProvider);
                      final picks = ref.watch(picksProvider);
                      final edits = ref.watch(editsProvider);
                      WidgetsBinding.instance.addPostFrameCallback((_) => ref
                          .read(marksProvider.notifier)
                          .ensure(favPhotos, edits.keys.toSet()));
                      // Tap-select wins over everything (sets never dropped) —
                      // the shared rule, OrderService.cartValue (7-Dec-2026).
                      final v = OrderService.cartValue(favPhotos,
                          picks: picks,
                          marks: marks,
                          piecesFor: ref.read(piecesProvider.notifier).piecesFor);
                      // ignore: discarded_futures
                      Stats.cartValue(v.known);
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Builder(builder: (_) {
                          final parcel = OrderService.activeParcel(
                              ref.read(sharedPreferencesProvider),
                              mobile: OrderService.savedCustomer(ref.read(sharedPreferencesProvider))?.mobile);
                          final bar = MinOrderBar(
                              progress: v.progress,
                              below: v.below,
                              amount: v.known,
                              compact: true,
                              addOnTo: parcel == null ? null : 'ORDER NO. ${parcel.serial ?? '-'}',
                              addOnUntil: parcel == null
                                  ? null
                                  : '${OrderService.untilLabel(parcel.until)} (${parcel.left} of ${OrderService.kMaxAddOns} add-ons left)');
                          // Owner 27-Oct (4): below ₹30,000 → popular designs to add
                          if (!v.below || parcel != null) return bar;
                          return Column(mainAxisSize: MainAxisSize.min, children: [
                            bar,
                            HotPicksRow(short: kMinOrderValue - v.known),
                          ]);
                        }),
                      );
                    }),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              onPressed: _sending
                                  ? null
                                  : () => _orderNow(favPhotos),
                              icon: const Icon(Icons.shopping_bag_rounded),
                              // shrinks to fit when the NOT IN APP box takes its place beside it
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: UText(
                                  t('Order now  ·  ${favPhotos.length}', 'ऑर्डर करें  ·  ${favPhotos.length}'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Owner 7-Dec-2026: search box "NOT IN APP" between ORDER NOW and SHARE
                        SizedBox(
                          height: 52,
                          width: 76,
                          child: OutlinedButton(
                            key: const ValueKey('cart-not-in-app-btn'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              side: const BorderSide(color: Color(0xFFE0C98A), width: 1.4),
                              backgroundColor: const Color(0xFFFFF8E7),
                            ),
                            onPressed: _openNotInApp,
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              const Icon(Icons.search_rounded, size: 22),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(t('NOT IN APP', 'ऐप में नहीं'),
                                    maxLines: 1,
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                              ),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 52,
                          child: OutlinedButton.icon(
                            onPressed:
                                _sending ? null : () => _sendAll(favPhotos),
                            icon: _sending
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Icon(Icons.share_rounded),
                            label: UText(_sending ? '…' : t('Share', 'शेयर'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
