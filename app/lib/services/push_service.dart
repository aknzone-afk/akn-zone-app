import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_service.dart';
import 'chat_service.dart';

/// Real push (owner 11-Oct-2026): when the shop sends the bill or replies,
/// the customer's phone rings even with the app closed. Firebase Cloud
/// Messaging (free) in the AKN Chat Firebase project; the cloud sends to the
/// device tokens registered here for this phone's customer mobiles.
class PushService {
  static const _cloud = 'https://asia-south2-akn-chat-a7dd8.cloudfunctions.net';
  static const _kSent = 'push_registered_v1';
  static const _kAsked = 'push_perm_asked_v1'; // times the OS prompt was shown
  static const _kAskedAt = 'push_perm_asked_at_v1';

  /// Bumped when a push arrives while the app is open → chat bubble re-checks.
  static final ValueNotifier<int> tick = ValueNotifier(0);
  static bool _ready = false;

  static FirebaseOptions get _options => Platform.isIOS
      ? const FirebaseOptions(
          apiKey: 'AIzaSyAxhdqiCBOmFltULEA3ZgB-dtuvaoGBePc',
          appId: '1:525747821627:ios:3fcec35ed6fb3db395d01e',
          messagingSenderId: '525747821627',
          projectId: 'akn-chat-a7dd8',
          storageBucket: 'akn-chat-a7dd8.firebasestorage.app',
          iosBundleId: 'com.bbsynthetics.catalog',
        )
      : const FirebaseOptions(
          apiKey: 'AIzaSyAlgcvy486z4PspfQQZRIUOa8yR3YpWTYI',
          appId: '1:525747821627:android:b87db67ed7ee231795d01e',
          messagingSenderId: '525747821627',
          projectId: 'akn-chat-a7dd8',
          storageBucket: 'akn-chat-a7dd8.firebasestorage.app',
        );

  /// Call once at start. [onOpen] runs when a push is tapped, with its
  /// "route" ("daily" / "/daily" = new designs, "/favorites" = cart reminder,
  /// "/orders" = My Orders, "/" = stay home, "/chat" or none = the chat).
  static Future<void> init(void Function(String? route) onOpen) async {
    if (_ready) return;
    try {
      await Firebase.initializeApp(options: _options);
      final fm = FirebaseMessaging.instance;
      await fm.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
      FirebaseMessaging.onMessage.listen((m) {
        // Owner 7-Dec-2026 (customer delight): only a chat push (no route or
        // "/chat") makes the chat bubble re-check — a cart reminder, orders,
        // invite or new-designs push has no new chat message to fetch.
        final r = m.data['route'];
        if (r == null || r == '/chat') tick.value++;
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen(m.data['route'] as String?));
      final first = await fm.getInitialMessage();
      if (first != null) onOpen(first.data['route'] as String?);
      fm.onTokenRefresh.listen((_) {
        _lastKey = null;
        _stale = true;
      });
      _ready = true;
    } catch (e) {
      debugPrint('push init: $e');
    }
  }

  static String? _lastKey;
  static bool _stale = false; // the token changed since the last post

  /// Tells the cloud which customer mobiles this phone follows. Cheap to call
  /// often: only posts when the token or the mobiles changed.
  static Future<void> register(SharedPreferences prefs, Dio dio) async {
    if (!_ready) return;
    final mobiles = [...ChatService.mobiles(prefs)];
    // Owner 14-Oct: the signed-up account's number too, so the "approved"
    // push reaches a customer still waiting for approval (no order yet).
    final acct = AccountService.mobileKey(prefs);
    if (acct != null && !mobiles.contains(acct)) mobiles.add(acct);
    if (mobiles.isEmpty) return;
    // Same numbers as the last successful post and no new token → nothing to
    // do (this runs with every 30-s chat poll).
    final last = _lastKey ?? prefs.getString(_kSent);
    if (!_stale && last != null && last.endsWith('|${mobiles.join(',')}')) {
      _lastKey = last;
      return;
    }
    try {
      final fm = FirebaseMessaging.instance;
      var st = (await fm.getNotificationSettings()).authorizationStatus;
      // Ask at most twice, a day apart (Android 13 denies for good after two
      // refusals; iOS asks only once anyway) — tester 13-Oct.
      final asked = prefs.getInt(_kAsked) ?? 0;
      final askedAt = prefs.getInt(_kAskedAt) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      final mayAsk = Platform.isIOS
          ? st == AuthorizationStatus.notDetermined
          : st != AuthorizationStatus.authorized && asked < 2 && now - askedAt > 86400000;
      if (mayAsk) {
        await prefs.setInt(_kAsked, asked + 1);
        await prefs.setInt(_kAskedAt, now);
        st = (await fm.requestPermission(alert: true, badge: true, sound: true)).authorizationStatus;
      }
      if (st == AuthorizationStatus.denied) return;
      // iPhone: the Apple push address — the cloud sends straight to Apple.
      final apns = Platform.isIOS ? await fm.getAPNSToken() : null;
      if (Platform.isIOS && apns == null) return; // not ready yet; next time
      String? token;
      try {
        token = await fm.getToken();
      } catch (_) {}
      token ??= apns; // FCM may refuse without Firebase's APNs setup; Apple's address is enough
      if (token == null) return;
      final key = '$token|${apns ?? ''}|${mobiles.join(',')}';
      if (key == _lastKey || key == prefs.getString(_kSent)) {
        _lastKey = key;
        return;
      }
      final r = await dio.post<dynamic>('$_cloud/registerPush',
          data: {
            'token': token,
            if (apns != null) 'apns': apns,
            'mobiles': mobiles,
            'platform': Platform.isIOS ? 'ios' : 'android'
          },
          options: Options(
              headers: {'x-app-key': 'akn-zone-app-v3'},
              contentType: Headers.jsonContentType,
              receiveTimeout: const Duration(seconds: 15)));
      if (r.statusCode == 200) {
        _lastKey = key;
        _stale = false;
        await prefs.setString(_kSent, key);
      }
    } catch (e) {
      debugPrint('push register: $e');
    }
  }

  /// Owner 7-Dec-2026 (customer delight): true when this phone refused the
  /// shop's notifications, so DAILY UPDATE can offer to turn the 9 PM
  /// new-design alert on. iPhone: the customer said no. Android: still off
  /// after BOTH of the app's own asks (Android 13 reads "off" before the first
  /// ask, so it never counts before then). A local status read only — no
  /// network, no Firestore, never asks the OS prompt itself.
  static Future<bool> alertsRefused(SharedPreferences prefs) async {
    if (!_ready) return false;
    try {
      final st = (await FirebaseMessaging.instance.getNotificationSettings()).authorizationStatus;
      if (Platform.isIOS) return st == AuthorizationStatus.denied;
      if (!Platform.isAndroid) return false;
      final off = st != AuthorizationStatus.authorized &&
          st != AuthorizationStatus.provisional &&
          st != AuthorizationStatus.notDetermined;
      return off && (prefs.getInt(_kAsked) ?? 0) >= 2;
    } catch (e) {
      debugPrint('push status: $e');
      return false;
    }
  }
}
