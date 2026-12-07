import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/marks_service.dart';
import '../services/order_service.dart';
import '../services/picks_service.dart';
import '../services/pieces_service.dart';
import 'providers.dart';

/// Owner 7-Dec-2026 (customer delight): the cart's running value (Σ printed price × pieces, the
/// same rule as the cart screen — [OrderService.cartValue]) for the MY CART button and the select
/// screen's "Added — cart ₹X of ₹30,000" note.
///
/// READ-ONLY: it only watches what the phone already holds. It never calls
/// `marksProvider.ensure` (that asks the cloud to read marked photos) — the cart screen still does
/// that when it is opened. An empty cart watches nothing else at all.
final cartValueProvider =
    Provider<({int known, int unpriced, bool below, double progress})>((ref) {
  final favs = ref.watch(favoritesProvider);
  if (favs.isEmpty) return OrderService.valueCheck(const []);
  final photos = ref.watch(photosProvider).where((p) => favs.contains(p.id));
  ref.watch(piecesProvider);
  final pc = ref.read(piecesProvider.notifier);
  return OrderService.cartValue(photos,
      picks: ref.watch(picksProvider),
      marks: ref.watch(marksProvider),
      piecesFor: pc.piecesFor);
});

/// The MY CART button's small second line: the cart amount ("₹18,400"), or null (no line) while
/// the amount is ₹0. Rebuilds only when the amount changes.
String? cartAmountSub(WidgetRef ref) {
  final known = ref.watch(cartValueProvider.select((v) => v.known));
  return known > 0 ? OrderService.formatRupees(known) : null;
}
