import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n.dart';
import '../services/order_service.dart';

/// Owner 7-Dec-2026 (customer delight): "ADD MORE TO THIS PARCEL". After a main order the
/// customer may add to the same parcel with NO ₹30,000 minimum for 24 hours, at most
/// [OrderService.kMaxAddOns] times (OrderService.activeParcel, owner 11/12-Oct). That window
/// only showed once something was in the cart again; this green button says it right after
/// ordering and in My Orders. Shown ONLY while the window is open (the caller checks
/// activeParcel). Reads this phone's saved orders only: no network, no Firestore.
class AddMoreToParcelButton extends StatelessWidget {
  /// When the add-on window closes (OrderService.activeParcel(...).until).
  final DateTime until;

  /// Add-ons still allowed; null hides the "x of N add-ons left" line.
  final int? left;
  final VoidCallback onPressed;
  const AddMoreToParcelButton({super.key, required this.until, required this.onPressed, this.left});

  static const green = Color(0xFF1B8E3A);

  /// "today 3:00 PM" / "tomorrow 9:15 AM" (OrderService.untilLabel) in the chosen language.
  static String whenLabel(DateTime until) {
    final en = OrderService.untilLabel(until);
    return t(en, en.replaceFirst('today', 'आज').replaceFirst('tomorrow', 'कल'));
  }

  @override
  Widget build(BuildContext context) {
    final when = whenLabel(until);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const ValueKey('add-more-parcel'),
          style: FilledButton.styleFrom(
            backgroundColor: green,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: onPressed,
          child: Text(
            t('➕ ADD MORE TO THIS PARCEL - no minimum till $when',
                '➕ इसी पार्सल में और जोड़ें - $when तक कोई मिनिमम नहीं'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, height: 1.25),
          ),
        ),
        if (left != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              t('$left of ${OrderService.kMaxAddOns} add-ons left',
                  '${OrderService.kMaxAddOns} में से $left बार और जोड़ सकते हैं'),
              key: const ValueKey('add-more-parcel-left'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: green, fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// The ADD MORE tap: the catalog, plus one short line that the new designs join this parcel.
void goAddMoreToParcel(BuildContext context, DateTime until) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final when = AddMoreToParcelButton.whenLabel(until);
  context.go('/');
  messenger?.showSnackBar(SnackBar(
    duration: const Duration(seconds: 5),
    content: Text(t(
        'Pick designs and add them to the cart - they join this parcel, no minimum till $when.',
        'डिज़ाइन चुनकर कार्ट में डालें - इसी पार्सल में जुड़ेंगे, $when तक कोई मिनिमम नहीं।')),
  ));
}
