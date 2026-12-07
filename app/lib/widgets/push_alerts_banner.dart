import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../providers/providers.dart';
import '../services/push_service.dart';

const _kHide = 'push_banner_hide_v1'; // when the customer tapped ✕ (ms since epoch)
const _kHideFor = Duration(days: 7);
const _kPackage = 'com.bbsynthetics.catalog_app'; // Android applicationId (fallback)

/// Owner 7-Dec-2026 (customer delight): a customer who refused notifications
/// never hears about the 9 PM "new designs" alert. On the DAILY UPDATE page
/// only (never at app start, never over the catalogue) a green bar offers to
/// turn them on: tap = this app's notification settings on the phone, ✕ =
/// hidden for 7 days. Shown only after the app's own asks were refused (see
/// PushService.alertsRefused). Local checks only: no network, no Firestore.
class PushAlertsBanner extends ConsumerStatefulWidget {
  const PushAlertsBanner({super.key});

  @override
  ConsumerState<PushAlertsBanner> createState() => _PushAlertsBannerState();
}

class _PushAlertsBannerState extends ConsumerState<PushAlertsBanner> with WidgetsBindingObserver {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the phone's settings with notifications switched on → the bar goes.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final hidAt = prefs.getInt(_kHide) ?? 0;
    final hidden = DateTime.now().millisecondsSinceEpoch - hidAt < _kHideFor.inMilliseconds;
    final show = !hidden && await PushService.alertsRefused(prefs);
    if (mounted && show != _show) setState(() => _show = show);
  }

  Future<void> _hide() async {
    final prefs = ref.read(sharedPreferencesProvider);
    setState(() => _show = false);
    await prefs.setInt(_kHide, DateTime.now().millisecondsSinceEpoch);
  }

  Future<void> _openSettings() async {
    try {
      if (Platform.isIOS) {
        // this app's page in iPhone Settings (Notifications is the first row)
        await launchUrl(Uri.parse('app-settings:'));
        return;
      }
      if (!Platform.isAndroid) return;
      var pkg = _kPackage;
      try {
        final p = (await PackageInfo.fromPlatform()).packageName;
        if (p.isNotEmpty) pkg = p;
      } catch (_) {}
      try {
        // Android 8+: straight to this app's notification switch
        await AndroidIntent(
          action: 'android.settings.APP_NOTIFICATION_SETTINGS',
          arguments: <String, dynamic>{'android.provider.extra.APP_PACKAGE': pkg},
        ).launch();
      } catch (_) {
        // no such page on this phone → the app's info page (Notifications inside)
        await AndroidIntent(
          action: 'android.settings.APPLICATION_DETAILS_SETTINGS',
          data: 'package:$pkg',
        ).launch();
      }
    } catch (e) {
      debugPrint('push settings: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Material(
      key: const ValueKey('push-banner'),
      color: const Color(0xFF1B8E3A),
      child: InkWell(
        key: const ValueKey('push-banner-on'),
        onTap: _openSettings,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 2, 6),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t('🔔 Get new designs every night at 9 PM - TURN ON', '🔔 हर रात 9 बजे नए डिज़ाइन - चालू करें'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t('Tap, then switch Notifications on', 'दबाएँ, फिर Notifications चालू करें'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('push-banner-close'),
              tooltip: t('Hide', 'छुपाएँ'),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: _hide,
            ),
          ]),
        ),
      ),
    );
  }
}
