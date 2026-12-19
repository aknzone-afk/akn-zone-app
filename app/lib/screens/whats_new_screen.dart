import 'package:catalog_app/widgets/caps_text.dart';
import 'package:flutter/material.dart';

import '../l10n.dart';

/// "What's new" — the list of improvements in this version, linked from the
/// bottom of the cart and the order screen.
class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({super.key});

  /// Owner 7-Dec-2026 (customer delight): what is new for customers in this version, on top.
  /// Through t() (English / Hindi), so it is a getter, not part of the const list below.
  static const _newVersion = '3.1.61';
  static List<(String, String, String)> get _newInVersion => [
        ('📤', t('Share photos & videos', 'फ़ोटो और वीडियो शेयर करें'),
            t('Select designs, tap Share and choose SEND PHOTOS & VIDEOS. With your own margin, tick SEND THE VIDEOS TOO — no price is shown in the videos.',
                'डिज़ाइन चुनें, शेयर दबाएँ और फ़ोटो और वीडियो भेजें चुनें। अपने मार्जिन के साथ भेजते समय वीडियो भी भेजें पर टिक करें — वीडियो में रेट नहीं दिखता।')),
        ('🎬', t('See the saree in a video', 'साड़ी का वीडियो देखें'),
            t('A design now opens straight on its own photo. Under it: SEE PHOTO and, when we have made one, SEE VIDEO — it plays right below the photo. Pause it, go 5 seconds back or forward, drag the line, or open it on the full screen.',
                'डिज़ाइन अब सीधे अपनी फ़ोटो पर खुलता है। नीचे फ़ोटो देखें और, अगर वीडियो बना है, तो वीडियो देखें — वीडियो फ़ोटो के ठीक नीचे चलता है। रोकें, 5 सेकंड आगे-पीछे करें, लाइन खींचें या पूरी स्क्रीन पर खोलें।')),
        ('🪪', t('Easier sign-up', 'आसान साइन-अप'),
            t('Aadhaar is optional. No GST? Only a photo or video of your business is needed.',
                'आधार ज़रूरी नहीं। GST नहीं है? सिर्फ़ आपके बिज़नेस की फ़ोटो या वीडियो चाहिए।')),
        ('🔎', t('Design not in the app?', 'डिज़ाइन ऐप में नहीं है?'),
            t('It is at the bottom of MY CART — no need to press ORDER NOW. SEARCH also shows its photo to PRE ORDER, and an old SORT never hides what you search.',
                'MY CART में सबसे नीचे है — ऑर्डर करें दबाने की ज़रूरत नहीं। SEARCH में भी उसकी फ़ोटो आती है, प्री ऑर्डर करें; पुराना SORT आपकी खोज नहीं छुपाता।')),
        ('🧮', t('Cart total while choosing', 'चुनते समय कार्ट का टोटल'),
            t('After DONE you see "cart ₹X of ₹30,000" and how much more to add. The amount also shows on MY CART.',
                'DONE के बाद दिखता है "कार्ट ₹X / ₹30,000" और कितना और जोड़ना है। रकम MY CART बटन पर भी दिखती है।')),
        ('➕', t('ADD MORE TO THIS PARCEL', 'इसी पार्सल में और जोड़ें'),
            t('Right after ordering and in My Orders: add to the same parcel with no minimum, till the time shown.',
                'ऑर्डर के तुरंत बाद और My Orders में: दिखाए गए समय तक बिना मिनिमम उसी पार्सल में जोड़ें।')),
        ('↩️', t('UNDO, CHANGE and SHARE', 'वापस, बदलें और शेयर'),
            t('Removed a design from MY CART by mistake? Tap UNDO. On the order screen a selected design shows CHANGE. Share any selected designs to your customers — your margin % is remembered.',
                'MY CART से गलती से डिज़ाइन हटा? वापस दबाएँ। ऑर्डर स्क्रीन पर चुने डिज़ाइन पर बदलें दिखता है। चुने हुए डिज़ाइन अपने ग्राहकों को शेयर करें — आपका मार्जिन % याद रहता है।')),
        ('👉', t('Swipe between designs', 'डिज़ाइन बदलने के लिए स्वाइप करें'),
            t('On the select screen swipe the photo left / right for the next / previous design. In MY CART the NOT IN APP button (between ORDER NOW and SHARE) finds any design by its number.',
                'चुनने वाली स्क्रीन पर फ़ोटो को बाएँ / दाएँ स्वाइप करें — अगला / पिछला डिज़ाइन। MY CART में ऐप में नहीं बटन (ऑर्डर करें और शेयर के बीच) से नंबर डालकर कोई भी डिज़ाइन ढूँढें।')),
        ('🔔', t('Notifications', 'नोटिफ़िकेशन'),
            t('A tap opens the right screen: cart reminder → MY CART, orders → My Orders. Turn on the 9 PM new-design alert from DAILY UPDATE.',
                'दबाते ही सही स्क्रीन खुलती है: कार्ट की याद → MY CART, ऑर्डर → My Orders। रात 9 बजे नए डिज़ाइन का अलर्ट DAILY UPDATE से चालू करें।')),
      ];

  static const _customer = <(String, String, String)>[
    ('🛒', 'ORDER NOW in the cart',
        'Send your whole selection to us in one tap — no need to forward photos on WhatsApp.'),
    ('🎯', 'Minimum order ₹30,000',
        'The bar shows the value so far, e.g. ₹12,000 / ₹30,000. Below ₹30,000 the app asks you to add a few more designs.'),
    ('🧮', 'Pieces counted from the photo',
        'Each design counts every saree in its photo — the open one plus each folded colour — so the value is right.'),
    ('➕', 'Add to your parcel (2 days)',
        'After you order, you can add more designs to the SAME parcel today and tomorrow — no ₹30,000 minimum for these add-ons.'),
    ('🏪', 'Old customer: just your mobile',
        'Choose OLD CUSTOMER, type your mobile and tap FIND — your party details come from our records automatically.'),
    ('🆕', 'New customer: full details',
        'Choose NEW CUSTOMER and fill every field (only GST / PAN / Aadhaar is optional).'),
    ('⛔', 'Minimum ₹30,000 is strict',
        'The box turns red below ₹30,000 and the order cannot be sent until you add more.'),
    ('📁', 'DONE takes you back',
        'After selecting from a design, DONE returns you to the same folder to keep choosing.'),
    ('🖼️', 'Cart shows your selection',
        'After DONE, the cart photo shows your green numbers and SET exactly as the shop will see them.'),
    ('📖', 'Picture guide',
        'The first time you select, a simple guide shows how: tap = 1 piece, tap again = 2, SET = all colours.'),
    ('🔁', 'Order again',
        'My Orders → "Order again" puts that order\'s designs back in your cart.'),
    ('🟩', 'One DO SELECTION button',
        'Every design has one clear DO SELECTION box (no small round icons). It opens the photo — tap the colours you want.'),
    ('👆', 'Tap to select pieces',
        'In the cart, tap a design: tap a saree = 1, again = 2, 3… (only sarees can be tapped). − SET + below = sets (1 set = one of every colour). Hold a number to type any quantity. Undo at the top.'),
    ('✔️', 'Your marks are understood',
        'Tick or line on a saree = only those; cross = not wanted; write a number (2, 3…) on a saree = that many pieces. The app reads your marks and counts the pieces.'),
    ('🔢', 'Pieces for each design',
        'Use + / − or tap the number to type how many pieces you want.'),
    ('✖️', 'Remove from this order only',
        'Drop a design from the order without losing it from your cart (Undo available).'),
    ('💾', 'Your details are remembered',
        'Next time just check and send. Ordering for another party? Tap "New party".'),
    ('📱', 'Mobile number check',
        'India: 10 digits starting with 6, 7, 8 or 9 (+91 / 0 removed automatically). Outside India: any number with country code.'),
    ('📮', 'Pincode check (India Post)',
        'Shows the city and state, fills Booking Place for you, warns if they don\'t match and stops a wrong pincode.'),
    ('🚚', 'Transport list',
        'Pick from 428 transports (search any word of the name) — or type your own.'),
    ('🧾', 'GST / PAN / Aadhaar (optional)',
        'Recognised automatically and the format is checked.'),
    ('📝', 'Message for us',
        'Colour, delivery date, packing — anything extra goes with the order.'),
    ('🖍️', 'Photos go exactly as you marked them',
        'Your ticks and markings on the photos reach us as they are.'),
    ('🔒', 'Never lose an order',
        'No internet? The order is saved on your phone and sent automatically later. See My Orders for the status.'),
    ('🔗', 'Open designs from videos',
        'Links like bbsynthetics.in/d/1444 open that design straight in the app. One link can carry many designs.'),
  ];

  static const _owner = <(String, String, String)>[
    ('📷', 'Photos first, then details',
        'Each order arrives as its photos (10 per album) — every photo captioned with D.No, price, pieces and folder — followed by one message with all the customer details and a ━━━ line.'),
    ('🎯', 'Only orders of ₹30,000+',
        'Price × pieces is checked in the app (same rule as AKN Chat). If a design has no price the order still comes, marked ⚠️ so you can check.'),
    ('🎯', 'Numbers on a clear spot',
        'Each number sits on a plain part of its own saree — never between two sarees.'),
    ('🧾', 'Clear total on the photo',
        'A dark line shows e.g. "2 SET (12) + 8 SELECTED = 20 SAREES".'),
    ('🔢', 'Serial order numbers',
        'Every order in the group ends with ORDER NO. 1, 2, 3… and two dots, then the next order.'),
    ('➕', 'Add-on orders marked',
        'Orders added within 2 days arrive as "ADD-ON to order …" so they go in the same parcel.'),
    ('💬', 'One-tap WhatsApp',
        'The mobile number in the order has a WhatsApp link — tap it to message the customer for the bill.'),
    ('🧮', 'Totals at the top',
        'Number of designs, total pieces and approximate value (from catalog prices).'),
    ('🔖', 'Order number',
        'Every order has its own number (e.g. AKN-1110-1215-K7Q), shown to the customer too.'),
    ('🌍', 'Foreign orders stand out',
        'Orders from outside India show the country in bold at the top.'),
    ('♻️', 'No duplicate photos',
        'If a send is interrupted, the retry continues where it stopped.'),
    ('🔑', 'Bot can be changed without a new app',
        'The Telegram bot and group are read from the website, so they can be replaced any time.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const UText("What's new")),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          UText(t('New in version $_newVersion', 'वर्ज़न $_newVersion में नया'),
              key: const ValueKey('whats-new-latest'),
              style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 6),
          for (final e in _newInVersion) _Item(e),
          const SizedBox(height: 18),
          const UText('For customers',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 6),
          for (final e in _customer) _Item(e),
          const SizedBox(height: 18),
          const UText('For the shop (in Telegram)',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          const SizedBox(height: 6),
          for (final e in _owner) _Item(e),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final (String, String, String) e;
  const _Item(this.e);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 32, child: Text(e.$1, style: const TextStyle(fontSize: 20))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(e.$3, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
