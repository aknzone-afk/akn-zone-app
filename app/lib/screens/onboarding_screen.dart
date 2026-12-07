import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:catalog_app/widgets/caps_text.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'dart:io' show Platform;
import '../config.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/account_service.dart';
import '../services/shop_location.dart';
import '../services/chat_service.dart';
import '../services/id_check.dart';
import '../services/order_service.dart';
import '../services/push_service.dart';
import '../services/transport_info.dart';
import '../theme.dart';
import 'tutorial_screen.dart';
import '../services/region_fallback.dart';

const _green = Color(0xFF1B8E3A);
const _dark = Color(0xFF1B1A18);
const _red = Color(0xFFD32F2F);

final _gstRe = RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][0-9A-Z]Z[0-9A-Z]$');
final _panRe = RegExp(r'^[A-Z]{5}\d{4}[A-Z]$');
final _aadhaarRe = RegExp(r'^[2-9]\d{11}$');

/// "+91 98xxxxxxxx" for an Indian number, "+<digits>" for a foreign one.
String _shownMobile(String raw, bool india) {
  if (india) {
    final m = OrderService.normalizeIndianMobile(raw);
    if (m != null) return '+91 $m';
  }
  final d = raw.replaceAll(RegExp(r'\D'), '');
  return d.isEmpty ? raw : '+$d';
}

Future<void> _openShopChat() async {
  try {
    await launchUrl(AccountService.chatLink(), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Big full-width button used on every onboarding screen.
class _BigButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;
  final bool busy;
  const _BigButton(
      {required this.label, this.icon, this.onPressed, this.color = _dark, this.busy = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Icon(icon ?? Icons.arrow_forward_rounded, size: 22),
        label: UText(label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, letterSpacing: 0.6)),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();
  @override
  Widget build(BuildContext context) => const UText(
        'B.B Synthetics',
        textAlign: TextAlign.center,
        style: TextStyle(
            fontFamily: 'Playfair',
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.0,
            color: kInk),
      );
}

/// Scrollable, centred page body that never overflows on a small phone.
class _Page extends StatelessWidget {
  final List<Widget> children;
  final PreferredSizeWidget? appBar;
  const _Page({required this.children, this.appBar});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ============================================================
/// ACCESS REMOVED / NOT APPROVED (owner 14-Oct)
/// ============================================================
class AccountRemovedScreen extends StatelessWidget {
  final bool declined;
  final VoidCallback onRetry;
  const AccountRemovedScreen({super.key, required this.declined, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return _Page(children: [
      const _Wordmark(),
      const SizedBox(height: 30),
      Icon(declined ? Icons.block_rounded : Icons.lock_outline_rounded, size: 64, color: _red),
      const SizedBox(height: 18),
      UText(declined ? 'Not approved' : 'Access removed',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _dark)),
      const SizedBox(height: 10),
      Text(
        declined
            ? 'Your account was not approved. Please contact B.B Synthetics.'
            : 'Your access to the B.B Synthetics catalog has been removed. Please contact B.B Synthetics.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, height: 1.5),
      ),
      const SizedBox(height: 28),
      const _BigButton(
          label: 'Chat on WhatsApp', icon: Icons.chat_rounded, color: _green, onPressed: _openShopChat),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const UText('Check again'),
      ),
    ]);
  }
}

/// ============================================================
/// ONBOARDING — WhatsApp verify → claim / sign up → approval
/// ============================================================
class OnboardingFlow extends StatefulWidget {
  /// Called when the saved account changed (approved / blocked / declined) —
  /// the gate then decides what to show.
  final VoidCallback onDone;
  const OnboardingFlow({super.key, required this.onDone});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

enum _Step { phone, waiting, mismatch, pick, form, pending }

class _OnboardingFlowState extends State<OnboardingFlow> with WidgetsBindingObserver {
  SharedPreferences? _prefs;
  bool _ready = false;
  _Step _step = _Step.phone;

  // 1. number
  String _country = 'India';
  final _phone = TextEditingController();
  String? _phoneErr;

  // 2. waiting for the WhatsApp message
  String? _code;
  String _typed = ''; // the number typed (normalized)
  Map<String, dynamic>? _held; // verified, but from another number than typed
  bool _mismatchOk = false;
  Timer? _poll;
  DateTime? _pollStart;
  bool _checking = false;
  bool _timedOut = false;
  String? _waitMsg;

  // 3. verified
  String _vMobile = '';
  bool _vIndia = true;
  bool _mismatch = false;
  List<Map<String, dynamic>> _parties = const [];
  String? _claiming;
  String? _pickErr;

  // 4. pending approval
  Timer? _pendTimer;
  bool _pendChecking = false;
  String? _pendMsg;

  bool get _india => _country == 'India';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _pendTimer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    // Back from WhatsApp → check at once; back to the pending screen → ask
    // the shop's answer at once.
    if (_step == _Step.waiting && !_timedOut) _checkNow();
    if (_step == _Step.pending) _checkPending();
  }

  Future<void> _init() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      final a = AccountService.saved(p);
      if (a != null && a['status'] == 'pending') {
        _vMobile = '${a['mobile'] ?? ''}';
        _vIndia = a['india'] != false;
        _step = _Step.pending;
        _startPending();
      } else {
        final c = AccountService.savedCode(p);
        if (c != null) {
          // The app was closed while the customer was in WhatsApp — carry on.
          _code = c.code;
          _typed = c.mobile;
          _country = OrderService.countries.contains(c.country) ? c.country : 'India';
          _phone.text = _india ? (OrderService.normalizeIndianMobile(c.mobile) ?? '') : c.mobile;
          _step = _Step.waiting;
          _startPolling(c.at);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _ready = true);
  }

  // ───────────────────────── 1 → 2: send the code ─────────────────────────

  Future<void> _verify() async {
    FocusScope.of(context).unfocus();
    const m = ''; // the number comes from WhatsApp itself
    final code = AccountService.newCode();
    setState(() {
      _phoneErr = null;
      _typed = m;
      _code = code;
      _waitMsg = null;
      _timedOut = false;
      _step = _Step.waiting;
    });
    try {
      final p = _prefs ?? await SharedPreferences.getInstance();
      await AccountService.saveCode(p, code: code, mobile: m, country: _country);
    } catch (_) {}
    _startPolling(DateTime.now());
    await _openWhatsApp();
  }

  Future<void> _openWhatsApp() async {
    final code = _code;
    if (code == null) return;
    var ok = false;
    // Owner 14-Oct: WhatsApp AND WhatsApp Business on the phone -> he chooses.
    final which = await _pickWhatsApp();
    if (which == 'cancel') return;
    try {
      if (which == 'business' || which == 'normal') {
        ok = await _openWhich(which!, code);
      } else {
        ok = await launchUrl(AccountService.whatsAppLink(code), mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
    if (!ok && mounted) {
      setState(() => _waitMsg =
          'WhatsApp could not be opened. Please install WhatsApp, or send "AKN LOGIN $code" '
          'to +91 70166 38059 on WhatsApp.');
    }
  }

  static const _waPkg = {'normal': 'com.whatsapp', 'business': 'com.whatsapp.w4b'};

  Future<bool> _hasWa(String which) async {
    try {
      if (Platform.isAndroid) {
        return await AndroidIntent(action: 'action_view', data: 'https://wa.me/1', package: _waPkg[which]).canResolveActivity() ?? false;
      }
      if (Platform.isIOS) {
        return await canLaunchUrl(Uri.parse(which == 'business' ? 'whatsapp-smb://' : 'whatsapp://'));
      }
    } catch (_) {}
    return false;
  }

  /// null = only one (or none) installed -> the normal link; 'cancel' = closed.
  Future<String?> _pickWhatsApp() async {
    final both = await _hasWa('normal') && await _hasWa('business');
    if (!both || !mounted) return null;
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Send the login code from which WhatsApp?',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Your account will be the number of the WhatsApp you choose.',
                style: TextStyle(fontSize: 13, color: Colors.black54)),
          ),
          ListTile(
            leading: const Icon(Icons.chat_rounded, color: _green),
            title: const Text('WhatsApp'),
            onTap: () => Navigator.pop(c, 'normal'),
          ),
          ListTile(
            leading: const Icon(Icons.storefront_rounded, color: _green),
            title: const Text('WhatsApp Business'),
            onTap: () => Navigator.pop(c, 'business'),
          ),
        ]),
      ),
    );
    return r ?? 'cancel';
  }

  Future<bool> _openWhich(String which, String code) async {
    final link = AccountService.whatsAppLink(code);
    if (Platform.isAndroid) {
      await AndroidIntent(action: 'action_view', data: link.toString(), package: _waPkg[which]).launch();
      return true;
    }
    final q = link.query; // phone=...&text=...
    final phone = link.pathSegments.isNotEmpty ? link.pathSegments.last : '';
    final scheme = which == 'business' ? 'whatsapp-smb' : 'whatsapp';
    final ok = await launchUrl(Uri.parse('$scheme://send?phone=$phone&$q'), mode: LaunchMode.externalApplication);
    if (!ok && which == 'business') {
      await Clipboard.setData(ClipboardData(text: 'AKN LOGIN $code'));
      if (mounted) {
        setState(() => _waitMsg = 'Copied "AKN LOGIN $code". Open WhatsApp Business, send it to +91 70166 38059, then come back.');
      }
      return true;
    }
    return ok;
  }

  void _startPolling(DateTime from) {
    _poll?.cancel();
    _pollStart = from;
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _checkNow());
  }

  Future<void> _checkNow({bool manual = false}) async {
    final code = _code;
    if (code == null || _checking || _step != _Step.waiting) return;
    if (_pollStart != null && DateTime.now().difference(_pollStart!) > const Duration(minutes: 10)) {
      _poll?.cancel();
      if (mounted) setState(() => _timedOut = true);
      if (!manual) return;
    }
    _checking = true;
    if (manual && mounted) setState(() {});
    try {
      final d = await AccountService.verify(code);
      if (!mounted || _code != code || _step != _Step.waiting) return;
      if (d == null) {
        if (manual) setState(() => _waitMsg = 'No internet — please check your connection and try again.');
        return;
      }
      if (d['verified'] == true) {
        _poll?.cancel();
        await _onVerified(d);
        return;
      }
      if (manual) {
        setState(() => _waitMsg = d['checking'] == true
            ? 'Message received — checking your number with our records, one moment…'
            : 'Not received yet. In WhatsApp, tap SEND on the "AKN LOGIN $code" message, then come back.');
      }
    } catch (_) {
    } finally {
      _checking = false;
      if (mounted && manual) setState(() {});
    }
  }

  void _changeNumber() {
    _poll?.cancel();
    _pendTimer?.cancel();
    final p = _prefs;
    if (p != null) {
      // ignore: discarded_futures
      AccountService.clear(p);
    }
    setState(() {
      _code = null;
      _waitMsg = null;
      _timedOut = false;
      _parties = const [];
      _pickErr = null;
      _pendMsg = null;
      _step = _Step.phone;
    });
  }

  // ───────────────────────── verified ─────────────────────────

  Map<String, dynamic> _accountFrom(Map d, String status) => {
        'mobile': _vMobile,
        'india': _vIndia,
        'status': status,
        'kind': d['kind'],
        'party': d['party'],
        'cust': d['cust'],
      };

  Future<void> _onVerified(Map<String, dynamic> d) async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    _vMobile = '${d['mobile'] ?? _typed}';
    _vIndia = d['india'] != false;
    final a = ChatService.key(_typed), b = ChatService.key(_vMobile);
    _mismatch = a != null && b != null && a != b;
    if (_mismatch && !_mismatchOk) {
      _held = d;
      if (mounted) setState(() => _step = _Step.mismatch);
      return;
    }
    final status = '${d['status'] ?? 'none'}';
    switch (status) {
      case 'approved':
        await AccountService.approve(p, _accountFrom(d, 'approved'));
        widget.onDone();
        return;
      case 'blocked':
      case 'declined':
        await AccountService.save(p, _accountFrom(d, status));
        await AccountService.clearCode(p);
        widget.onDone();
        return;
      case 'pending':
        await AccountService.save(p, _accountFrom(d, 'pending'));
        if (!mounted) return;
        setState(() => _step = _Step.pending);
        _startPending();
        return;
    }
    final parties = <Map<String, dynamic>>[
      for (final x in (d['parties'] as List? ?? const []))
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    if (!mounted) return;
    setState(() {
      _parties = parties;
      _step = parties.isNotEmpty ? _Step.pick : _Step.form;
    });
  }

  /// The verified number, shown when it differs from the typed one.
  Widget _mismatchNote() {
    if (!_mismatch) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFFB74D)),
      ),
      child: Text(
        'Verified number: ${_shownMobile(_vMobile, _vIndia)}\n'
        '(the WhatsApp message came from this number, not ${_shownMobile(_typed, _india)}).',
        style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4),
      ),
    );
  }

  // ───────────────────────── existing customer ─────────────────────────

  Future<void> _claim(Map<String, dynamic> pt) async {
    final code = _code;
    final name = '${pt['name'] ?? ''}';
    if (code == null || name.isEmpty || _claiming != null) return;
    setState(() {
      _claiming = name;
      _pickErr = null;
    });
    try {
      final loc = await ShopLocation.ask(context);
      if (!mounted) return;
      final d = await AccountService.claim(code, name, loc: loc ?? {'denied': true});
      if (!mounted) return;
      if (d == null) {
        setState(() => _pickErr = 'No internet — please try again.');
        return;
      }
      if (d['ok'] != true) {
        setState(() => _pickErr = '${d['error'] ?? 'Could not select this account. Please try again.'}');
        return;
      }
      String v(String k) => '${pt[k] ?? ''}'.trim();
      final account = <String, dynamic>{
        'mobile': _vMobile,
        'india': _vIndia,
        'status': '${d['status'] ?? 'pending'}',
        'kind': 'existing',
        'party': name,
        'cust': {
          'billName': name,
          'address': v('address'),
          'pincode': v('pincode'),
          'bookingPlace': v('dest'),
          'transport': v('transport'),
          'taxId': v('gstin'),
          'country': _vIndia ? 'India' : (_india ? 'Other' : _country),
        },
      };
      await _afterSubmit(account);
    } finally {
      if (mounted) setState(() => _claiming = null);
    }
  }

  /// accountClaim / accountSignup answered → approved enters the app,
  /// blocked shows the removed screen, pending waits for the shop.
  Future<void> _afterSubmit(Map<String, dynamic> account) async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    final status = '${account['status']}';
    if (status == 'approved') {
      await AccountService.approve(p, account);
      widget.onDone();
      return;
    }
    await AccountService.save(p, account);
    if (status == 'blocked' || status == 'declined') {
      await AccountService.clearCode(p);
      widget.onDone();
      return;
    }
    await AccountService.clearCode(p);
    if (!mounted) return;
    setState(() => _step = _Step.pending);
    _startPending();
  }

  // ───────────────────────── pending approval ─────────────────────────

  void _startPending() {
    _pendTimer?.cancel();
    _pendTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkPending());
    // So the approval push reaches this phone (the account's number).
    final p = _prefs;
    if (p != null) {
      // ignore: discarded_futures
      PushService.register(p, AccountService.dio);
    }
  }

  Future<void> _checkPending({bool manual = false}) async {
    if (_pendChecking) return;
    _pendChecking = true;
    if (manual && mounted) setState(() {});
    try {
      final p = _prefs ?? await SharedPreferences.getInstance();
      final a = AccountService.saved(p);
      final mobile = '${a?['mobile'] ?? _vMobile}';
      if (mobile.isEmpty) return;
      final d = await AccountService.checkStatus(mobile);
      if (!mounted || _step != _Step.pending) return;
      if (d == null) {
        if (manual) setState(() => _pendMsg = 'No internet — will check again by itself.');
        return;
      }
      final status = '${d['status'] ?? ''}';
      final merged = <String, dynamic>{
        ...?a,
        'mobile': mobile,
        'status': status,
        if (d['kind'] != null) 'kind': d['kind'],
        if (d['party'] != null) 'party': d['party'],
        if (d['cust'] is Map) 'cust': d['cust'],
      };
      switch (status) {
        case 'approved':
          _pendTimer?.cancel();
          await AccountService.approve(p, merged);
          widget.onDone();
          return;
        case 'blocked':
        case 'declined':
          _pendTimer?.cancel();
          await AccountService.save(p, merged);
          widget.onDone();
          return;
        case 'none':
          // The shop has no request for this number any more — start again.
          _pendTimer?.cancel();
          await AccountService.clear(p);
          if (!mounted) return;
          setState(() {
            _step = _Step.phone;
            _phoneErr = 'Your request was not found. Please verify your number again.';
          });
          return;
      }
      if (manual) setState(() => _pendMsg = 'Still waiting for approval — checked just now.');
    } catch (_) {
    } finally {
      _pendChecking = false;
      if (mounted && manual) setState(() {});
    }
  }

  // ───────────────────────── screens ─────────────────────────

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    switch (_step) {
      case _Step.phone:
        return _phoneScreen();
      case _Step.waiting:
        return _waitingScreen();
      case _Step.mismatch:
        return _mismatchScreen();
      case _Step.pick:
        return _pickScreen();
      case _Step.form:
        return _SignupForm(
          code: _code ?? '',
          prefs: _prefs,
          india: _vIndia,
          country: _vIndia ? 'India' : (_india ? 'Other' : _country),
          header: _mismatchNote(),
          abroad: _abroad,
          mobileLabel: _abroad ? '' : _shownMobile(_vMobile, _vIndia),
          onBack: _abroad
              ? () => setState(() {
                    _abroad = false;
                    _step = _Step.phone;
                  })
              : (_parties.isNotEmpty ? () => setState(() => _step = _Step.pick) : _changeNumber),
          onResult: (status, cust) => _afterSubmit({
            'mobile': _abroad ? '${cust['mobile'] ?? ''}' : _vMobile,
            'india': _vIndia,
            'status': status,
            'kind': 'new',
            'party': null,
            'cust': cust,
          }),
        );
      case _Step.pending:
        return _pendingScreen();
    }
  }

  /// Typed number != the number whose WhatsApp sent the code.
  Widget _mismatchScreen() {
    final sent = _shownMobile(_vMobile, _vIndia);
    return _Page(children: [
      const _Wordmark(),
      const SizedBox(height: 26),
      const Icon(Icons.phonelink_lock_rounded, size: 56, color: _red),
      const SizedBox(height: 12),
      const Text('Number does not match',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _dark)),
      const SizedBox(height: 10),
      Text(
        'You typed ${_shownMobile(_typed, _india)}, but the WhatsApp message was sent from $sent.\n\n'
        'For safety the app opens only for the number whose WhatsApp sent the message.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, height: 1.5),
      ),
      const SizedBox(height: 24),
      _BigButton(
        label: 'Continue as $sent',
        icon: Icons.check_circle_rounded,
        color: _green,
        onPressed: () {
          final d = _held;
          if (d == null) return;
          _mismatchOk = true;
          // ignore: discarded_futures
          _onVerified(d);
        },
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: () {
          _held = null;
          _mismatchOk = false;
          _changeNumber();
        },
        child: const UText('Use another number'),
      ),
    ]);
  }

  /// Owner 14-Oct: network location — 'IN', another code, or null (unknown).
  String? _netCountry;
  bool _abroad = false;

  Future<void> _checkNetCountry() async {
    try {
      final r = await AccountService.dio.get<String>('https://www.cloudflare.com/cdn-cgi/trace',
          options: Options(receiveTimeout: const Duration(seconds: 5), sendTimeout: const Duration(seconds: 5)));
      final m = RegExp(r'^loc=([A-Z]{2})$', multiLine: true).firstMatch(r.data ?? '');
      if (m != null && mounted) setState(() => _netCountry = m.group(1));
    } catch (_) {}
  }

  /// Google Play / App Store reviewers: user ID + password from the store notes.
  Future<void> _reviewerLogin() async {
    final u = TextEditingController(), pw = TextEditingController();
    String? err;
    var busy = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
        title: const Text('Store reviewer login'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: u, keyboardType: TextInputType.emailAddress, autocorrect: false,
              decoration: const InputDecoration(labelText: 'User ID')),
          TextField(controller: pw, obscureText: true, autocorrect: false,
              decoration: const InputDecoration(labelText: 'Password')),
          if (err != null)
            Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(err!, style: const TextStyle(color: _red, fontWeight: FontWeight.w700))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: busy ? null : () async {
              setD(() { busy = true; err = null; });
              final d = await AccountService.demoLogin(u.text.trim(), pw.text.trim());
              if (d != null && d['ok'] == true) {
                final p = _prefs ?? await SharedPreferences.getInstance();
                await AccountService.approve(p, {
                  'mobile': d['mobile'], 'india': true, 'status': 'approved',
                  'kind': d['kind'], 'party': d['party'], 'cust': d['cust'],
                });
                if (c.mounted) Navigator.pop(c, true);
                return;
              }
              if (!c.mounted) return; // dialog closed while checking
              setD(() { busy = false; err = d == null ? 'No internet — please try again.' : '${d['error'] ?? 'Could not log in.'}'; });
            },
            child: const Text('Log in'),
          ),
        ],
      )),
    );
    if (ok == true && mounted) widget.onDone();
  }

  Widget _phoneScreen() {
    if (_netCountry == null) {
      // ignore: discarded_futures
      _checkNetCountry();
    }
    return _Page(children: [
      // Owner 29-Oct: no reviewer button for customers — store reviewers
      // long-press the logo (told in the review notes).
      GestureDetector(onLongPress: _reviewerLogin, child: const _Wordmark()),
      const SizedBox(height: 26),
      const Text('Welcome to B.B Synthetics',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _dark)),
      const SizedBox(height: 8),
      const Text('Log in with your WhatsApp — no number to type.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4)),
      const SizedBox(height: 22),
      _BigButton(
          label: 'Login with WhatsApp', icon: Icons.chat_rounded, color: _green, onPressed: _verify),
      // Owner 19-Oct: outside India too — WhatsApp login only (any country).
      if (_netCountry != null && _netCountry != 'IN') ...[
        const SizedBox(height: 14),
        const Text('Outside India? Login with WhatsApp works with any country number.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.35)),
      ],
      if (false) ...[
        const SizedBox(height: 18),
        const Text('Outside India? No login needed.',
            textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => setState(() {
            _abroad = true;
            _vIndia = false;
            _country = 'Other';
            _step = _Step.form;
          }),
          icon: const Icon(Icons.public_rounded),
          label: const UText('Continue — I am outside India'),
        ),
      ],
      const SizedBox(height: 12),
      const Text(
        'WhatsApp opens with a message ready — just tap SEND and come back to this app.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: Colors.black54, height: 1.4),
      ),
      TextButton(
        onPressed: () => launchUrl(Uri.parse(kPrivacyUrl), mode: LaunchMode.externalApplication),
        child: const Text('Privacy policy', style: TextStyle(fontSize: 12.5)),
      ),
    ]);
  }

  Widget _waitingScreen() {
    final code = _code ?? '';
    return _Page(children: [
      const _Wordmark(),
      const SizedBox(height: 28),
      if (!_timedOut)
        const Center(
            child: SizedBox(
                width: 46, height: 46, child: CircularProgressIndicator(strokeWidth: 4, color: _green)))
      else
        const Icon(Icons.timer_off_outlined, size: 52, color: _red),
      const SizedBox(height: 20),
      Text(_timedOut ? 'Time is up' : 'Waiting for your WhatsApp message',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _dark)),
      const SizedBox(height: 10),
      Text(
        _timedOut
            ? 'We did not receive the message. Tap SEND A NEW CODE to try again.'
            : 'In WhatsApp, tap SEND on the message "AKN LOGIN $code". '
                'This screen moves on by itself once it is received.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, height: 1.45),
      ),
      if (!_timedOut && code.isNotEmpty) ...[
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kHairline),
            ),
            child: QrImageView(
                data: AccountService.whatsAppLink(code).toString(), size: 150, padding: EdgeInsets.zero),
          ),
        ),
        const SizedBox(height: 8),
        Text('Code: $code',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2, color: _dark)),
        const SizedBox(height: 6),
        const Text(
          'Using an iPad or another phone? Scan this QR with the phone that has WhatsApp and tap SEND there.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Colors.black54, height: 1.45),
        ),
      ],
      const SizedBox(height: 8),
      if (_typed.isNotEmpty)
      Text('Number: ${_shownMobile(_typed, _india)}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.black54)),
      if (_waitMsg != null) ...[
        const SizedBox(height: 12),
        Text(_waitMsg!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _red, fontWeight: FontWeight.w700, height: 1.4)),
      ],
      const SizedBox(height: 24),
      if (_timedOut)
        _BigButton(
            label: 'Send a new code', icon: Icons.chat_rounded, color: _green, onPressed: _verify)
      else ...[
        _BigButton(
            label: 'Open WhatsApp again',
            icon: Icons.chat_rounded,
            color: _green,
            onPressed: _openWhatsApp),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _checking ? null : () => _checkNow(manual: true),
          icon: _checking
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.done_all_rounded),
          label: const UText("I've sent it — check"),
        ),
      ],
      const SizedBox(height: 6),
      TextButton(onPressed: _changeNumber, child: const UText('Start again')),
    ]);
  }

  Widget _partyTile(Map<String, dynamic> pt) {
    String v(String k) => '${pt[k] ?? ''}'.trim();
    final lines = <String>[
      if (v('address').isNotEmpty) v('address'),
      [v('dest'), v('pincode')].where((s) => s.isNotEmpty).join(' - '),
    ].where((s) => s.isNotEmpty).toList();
    final busy = _claiming == v('name');
    return Card(
      margin: const EdgeInsets.only(top: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kHairline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _claiming != null ? null : () => _claim(pt),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.storefront_rounded, color: _green),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v('name'),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _dark)),
                if (lines.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(lines.join('\n'), style: const TextStyle(height: 1.35)),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }

  Widget _pickScreen() {
    return _Page(children: [
      const _Wordmark(),
      const SizedBox(height: 22),
      _mismatchNote(),
      const Text('✓ Number verified',
          textAlign: TextAlign.center,
          style: TextStyle(color: _green, fontWeight: FontWeight.w800, fontSize: 15)),
      const SizedBox(height: 6),
      const Text('Select your account',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _dark)),
      const SizedBox(height: 6),
      Text(
        _parties.length == 1
            ? 'This number is already with us. Tap your account to continue.'
            : 'This number has ${_parties.length} accounts with us. Tap yours to continue.',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, height: 1.4),
      ),
      const SizedBox(height: 6),
      for (final pt in _parties) _partyTile(pt),
      if (_pickErr != null) ...[
        const SizedBox(height: 12),
        Text(_pickErr!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _red, fontWeight: FontWeight.w700)),
      ],
      const SizedBox(height: 18),
      TextButton(
        onPressed: _claiming != null ? null : () => setState(() => _step = _Step.form),
        child: const Text('My account is not in this list — sign up as a new customer',
            textAlign: TextAlign.center),
      ),
      TextButton(onPressed: _changeNumber, child: const UText('Start again')),
    ]);
  }

  Widget _pendingScreen() {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _checkPending(manual: true),
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: box.maxHeight.isFinite && box.maxHeight > 48 ? box.maxHeight - 48 : 0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Wordmark(),
                        const SizedBox(height: 28),
                        const Icon(Icons.hourglass_top_rounded, size: 60, color: _green),
                        const SizedBox(height: 18),
                        const Text('Waiting for approval',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _dark)),
                        const SizedBox(height: 10),
                        const Text(
                          'Thank you! B.B Synthetics is checking your details. We will notify you as soon '
                          'as your account is approved — the catalog then opens by itself.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, height: 1.5),
                        ),
                        if (_vMobile.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text('Number: ${_shownMobile(_vMobile, _vIndia)}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.black54)),
                        ],
                        if (_pendMsg != null) ...[
                          const SizedBox(height: 10),
                          Text(_pendMsg!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 13, color: Colors.black54)),
                        ],
                        const SizedBox(height: 26),
                        _BigButton(
                          label: 'Check now',
                          icon: Icons.refresh_rounded,
                          busy: _pendChecking,
                          onPressed: () => _checkPending(manual: true),
                        ),
                        const SizedBox(height: 6),
                        TextButton(onPressed: _changeNumber, child: const UText('Start again')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ============================================================
/// SIGN-UP FORM (owner 14-Oct) — India: full details + GST, else PAN +
/// photo, else Aadhaar + photo. Abroad: name, address, city, country.
/// ============================================================
class _SignupForm extends StatefulWidget {
  final String code;
  final SharedPreferences? prefs;
  final bool india;
  final String country;
  final Widget header;
  final String mobileLabel;
  final VoidCallback onBack;

  /// Owner 14-Oct: customer abroad, no WhatsApp login — the form asks the
  /// mobile number (with country code) and the cloud approves at once.
  final bool abroad;

  /// accountSignup's status + the details sent (without the photo).
  final Future<void> Function(String status, Map<String, dynamic> cust) onResult;
  const _SignupForm({
    required this.code,
    required this.prefs,
    required this.india,
    required this.country,
    required this.header,
    required this.mobileLabel,
    required this.onBack,
    required this.onResult,
    this.abroad = false,
  });

  @override
  State<_SignupForm> createState() => _SignupFormState();
}

class _KycPhoto {
  final Uint8List jpg;
  final String text;
  const _KycPhoto(this.jpg, this.text);
}

class _SignupFormState extends State<_SignupForm> {
  final _formKey = GlobalKey<FormState>();
  final _contact = TextEditingController();
  final _bill = TextEditingController();
  final _address = TextEditingController();
  final _pin = TextEditingController();
  final _place = TextEditingController();
  final _transport = TextEditingController();
  final _transportFocus = FocusNode();
  final _gst = TextEditingController();
  final _mobileAbroad = TextEditingController();
  final _pan = TextEditingController();
  final _aadhaar = TextEditingController();
  late String _country = widget.country;

  _KycPhoto? _panPhoto;
  _KycPhoto? _aadhaarPhoto;
  _KycPhoto? _aadhaarPhoto2; // the other side (owner 15-Oct: front + back)
  _KycPhoto? _cardPhoto; // shop / visiting card (existing business, no GST)

  /// Owner 14-Oct: an existing saree business without GST shows its card.
  // business proof (owner 15-Oct); never outside India (owner 20-Oct)
  bool get _needCard => _india && !_hasGst;
  final _bizNote = TextEditingController();
  XFile? _proofVideo; // owner 15-Oct: business proof may be a video
  String? _proofKind; // 'existing' (photo) | 'startup' (live video)
  int _proofVideoBytes = 0;
  String? _uploadMsg;

  Future<void> _pickProofVideo() async {
    FocusScope.of(context).unfocus();
    const src = ImageSource.camera; // owner: a LIVE video, not from the gallery
    try {
      final v = await ImagePicker().pickVideo(source: src, maxDuration: const Duration(seconds: 60));
      if (v == null) return;
      final n = await v.length();
      if (n > 48 * 1024 * 1024) {
        if (mounted) {
          setState(() => _bizErr =
              'This video is too big (${(n / 1048576).round()} MB). Please record a shorter one — 20–30 seconds is enough.');
        }
        return;
      }
      if (mounted) {
        setState(() {
          _proofVideo = v;
          _proofVideoBytes = n;
          _bizErr = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _bizErr = 'Could not open the camera / gallery. Please try again.');
    }
  }
  bool _reading = false;
  String? _photoErr;

  // GST check (like the order form).
  String? _gstNote;
  bool _gstOk = false;
  bool _gstChecking = false;
  String? _gstLooked;

  // Pincode check.
  PincodeInfo? _pinInfo;
  bool _pinChecking = false;
  bool _pinNotFound = false;
  Timer? _pinDebounce;

  List<String> _transports = const [];
  TransportInfo? _tInfo;

  bool _sending = false;
  String? _error;

  /// 'new_startup' | 'existing_business' (owner 14-Oct, required).
  String? _businessType;
  String? _bizErr;

  bool get _india => widget.india;

  @override
  void initState() {
    super.initState();
    if (_country == 'India' && !_india) _country = 'Other';
    _gst.addListener(_onGstTyped);
    _pan.addListener(_refresh);
    _gst.addListener(_refresh);
    _aadhaar.addListener(_refresh);
    _pin.addListener(_onPinChanged);
    _place.addListener(() => setState(() {}));
    _transport.addListener(() => setState(() {}));
    OrderService.transports().then((t) {
      if (mounted) setState(() => _transports = t);
    });
    final p = widget.prefs;
    if (p != null) {
      TransportInfo.load(p, AccountService.dio).then((i) {
        if (mounted) setState(() => _tInfo = i);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _pinDebounce?.cancel();
    _gst.removeListener(_onGstTyped);
    _pan.removeListener(_refresh);
    _gst.removeListener(_refresh);
    _aadhaar.removeListener(_refresh);
    _pin.removeListener(_onPinChanged);
    for (final c in [_contact, _bill, _address, _pin, _place, _transport, _gst, _pan, _aadhaar]) {
      c.dispose();
    }
    _transportFocus.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  String _norm(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  void _onGstTyped() {
    final g = _norm(_gst.text);
    if (gstValid(g)) {
      // ignore: discarded_futures
      _gstLookup(g);
    } else if (_gstNote != null || _gstLooked != null) {
      final was = _gstLooked;
      // GST removed -> drop the PAN it had filled in.
      if (was != null && was.length >= 12 && _norm(_pan.text) == was.substring(2, 12)) _pan.clear();
      setState(() {
        _gstNote = null;
        _gstLooked = null;
        _gstOk = false;
        _gstChecking = false;
      });
    }
  }

  /// Owner 14-Oct: same GST check as the order form — a verified GST fills
  /// bill name, address, pincode and city.
  Future<void> _gstLookup(String g) async {
    if (g == _gstLooked) return;
    _gstLooked = g;
    setState(() {
      _gstChecking = true;
      _gstOk = false;
      _gstNote = 'Checking GST number…';
    });
    // Owner 17-Nov: sign-up must never get stuck on the GST check. Busy
    // server → try 3 times; still no answer (or the 5-number limit) → a GST
    // number whose check digit is right is accepted as typed, and the customer
    // fills bill name / address. The shop sees the GST on the approval card.
    Map<String, dynamic>? r;
    for (var i = 0; i < 3; i++) {
      r = await OrderService.gstLookup(AccountService.dio, g);
      if (!mounted || _gstLooked != g) return;
      if (r != null) break; // an answer (even "limit") - no point retrying
      await Future<void>.delayed(Duration(seconds: 2 + i * 2));
      if (!mounted || _gstLooked != g) return;
    }
    if (r == null || r['found'] != true) {
      final reason = r == null ? 'unreachable' : '${r['reason'] ?? ''}';
      setState(() {
        _gstChecking = false;
        _pan.text = g.substring(2, 12); // PAN is inside the GST number
        // A correct-format GST that the portal simply did not answer for is fine.
        // wrong number (bad format, or the GST portal says it does not exist) = stop;
        // portal / server did not answer = let them in
        _gstOk = reason != 'format' && reason != 'notfound' && reason != 'limit';
        _gstNote = _gstOk
            ? '✓ GST number accepted. Please fill your bill name and address below.'
            : reason == 'limit'
                ? '✗ Only 1 GST number can be checked per mobile. Please call the shop, or use PAN instead.'
                : '✗ This GST number is not correct — please check it and type it again, or use PAN instead.';
      });
      _gstLooked = null; // typing it again (or correcting it) checks again
      return;
    }
    final res = r; // non-null here (the block above returned otherwise)
    final status = '${res['status'] ?? ''}';
    final name = '${res['tradeName'] ?? ''}'.isNotEmpty ? '${res['tradeName']}' : '${res['legalName'] ?? ''}';
    setState(() {
      _gstChecking = false;
      if (name.isNotEmpty) _bill.text = name;
      _pan.text = g.substring(2, 12); // PAN is inside the GST number
      if ('${res['address'] ?? ''}'.isNotEmpty) _address.text = '${res['address']}';
      if ('${res['pin'] ?? ''}'.isNotEmpty) _pin.text = '${res['pin']}';
      if ('${res['city'] ?? ''}'.isNotEmpty && _place.text.trim().isEmpty) {
        _place.text = '${res['city']}';
      }
      _gstOk = status.toLowerCase() == 'active' || status.isEmpty;
      _gstNote = _gstOk
          ? '✓ GST verified — ${res['legalName'] ?? name}. Details filled; change anything if needed.'
          : '✗ This GST number is $status on the GST portal — correct it, or use PAN instead.';
    });
  }

  void _onPinChanged() {
    _pinDebounce?.cancel();
    final pin = _pin.text.trim();
    if (!_india || !RegExp(r'^[1-9]\d{5}$').hasMatch(pin)) {
      if (_pinInfo != null || _pinNotFound || _pinChecking) {
        setState(() {
          _pinInfo = null;
          _pinNotFound = false;
          _pinChecking = false;
        });
      }
      return;
    }
    _pinDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() => _pinChecking = true);
      try {
        final info = await OrderService.lookupPincode(AccountService.dio, pin);
        if (!mounted || _pin.text.trim() != pin) return;
        setState(() {
          _pinInfo = info;
          _pinNotFound = info == null;
          if (info != null && _place.text.trim().isEmpty) _place.text = info.district;
        });
      } catch (_) {
        // Offline: skip the check, never block the sign-up.
        if (mounted) {
          setState(() {
            _pinInfo = null;
            _pinNotFound = false;
          });
        }
      } finally {
        if (mounted) setState(() => _pinChecking = false);
      }
    });
  }

  // ───────────────────────── ID photo ─────────────────────────

  Future<void> _pickPhoto(bool aadhaar, {bool card = false, bool second = false}) async {
    FocusScope.of(context).unfocus();
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_rounded),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_rounded),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (src == null || !mounted) return;
    setState(() {
      _reading = true;
      _photoErr = null;
    });
    try {
      final x = await ImagePicker()
          .pickImage(source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
      if (x == null) return;
      var bytes = await x.readAsBytes();
      try {
        final jpg = await FlutterImageCompress.compressWithList(bytes,
            minWidth: 1600, minHeight: 1600, quality: 80, format: CompressFormat.jpeg);
        if (jpg.isNotEmpty) bytes = jpg;
      } catch (_) {}
      // Read the card on the phone (free) — sent with the photo.
      var text = '';
      try {
        final rec = TextRecognizer(script: TextRecognitionScript.latin);
        text = (await rec.processImage(InputImage.fromFilePath(x.path))).text;
        await rec.close();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        final ph = _KycPhoto(bytes, text);
        if (card) {
          _cardPhoto = ph;
        } else if (aadhaar) {
          if (second) {
            _aadhaarPhoto2 = ph;
          } else {
            _aadhaarPhoto = ph;
          }
          final n = _readAadhaar(_aadhaarPhoto?.text ?? '');
          _aadhaar.text = n.isNotEmpty ? n : _readAadhaar(_aadhaarPhoto2?.text ?? '');
        } else {
          _panPhoto = ph;
          _pan.text = _readPan(text);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _photoErr = 'Could not open the camera / gallery. Please try again.');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  static String _readPan(String text) {
    final up = text.toUpperCase();
    final re = RegExp(r'[A-Z]{3}[PCHFATBLJG][A-Z]\d{4}[A-Z]');
    for (final t in up.split(RegExp(r'\s+'))) {
      final m = re.firstMatch(t.replaceAll(RegExp(r'[^A-Z0-9]'), ''));
      if (m != null) return m.group(0)!;
    }
    for (final line in up.split('\n')) {
      final m = re.firstMatch(line.replaceAll(RegExp(r'[^A-Z0-9]'), ''));
      if (m != null) return m.group(0)!;
    }
    return '';
  }

  static String _readAadhaar(String text) {
    for (final m in RegExp(r'(?<!\d)(\d{4})\s?(\d{4})\s?(\d{4})(?!\d)').allMatches(text)) {
      final n = '${m.group(1)}${m.group(2)}${m.group(3)}';
      if (aadhaarValid(n)) return n;
    }
    return '';
  }

  /// Aadhaar FRONT: name / photo side (DOB, gender).
  static bool _aadhaarFront(String t) =>
      RegExp(r'\bDOB\b|D\.O\.B|Date of Birth|Year of Birth|\bYOB\b|\bMale\b|\bFemale\b|Transgender', caseSensitive: false)
          .hasMatch(t);

  /// Aadhaar BACK: the address side (6-digit pincode or "Address").
  static bool _aadhaarBack(String t) =>
      RegExp(r'(?<!\d)[1-9]\d{5}(?!\d)').hasMatch(t) || RegExp(r'address', caseSensitive: false).hasMatch(t);

  /// Both sides received: two photos (one with the address), or one photo
  /// that shows front and back together.
  bool get _aadhaarBothSides {
    final a = _aadhaarPhoto, b = _aadhaarPhoto2;
    if (a == null) return false;
    if (b != null) return _aadhaarBack(a.text) || _aadhaarBack(b.text);
    return _aadhaarFront(a.text) && _aadhaarBack(a.text);
  }

  /// Which side the customer still has to add (single photo only).
  String get _aadhaarMissingSide {
    final a = _aadhaarPhoto;
    if (a == null || _aadhaarPhoto2 != null || _aadhaarBothSides) return '';
    return _aadhaarBack(a.text) ? 'FRONT side (with your photo)' : 'BACK side (with your address)';
  }

  /// Aadhaar: front + back (2 photos), or one photo showing both sides.
  Widget _aadhaarPhotos() {
    final a = _aadhaarPhoto, b = _aadhaarPhoto2;
    final num = _aadhaar.text;
    final numOk = aadhaarValid(num);
    final missing = _aadhaarMissingSide;
    Widget pic(_KycPhoto p) => Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(color: kLinen, height: 130, child: Image.memory(p.jpg, fit: BoxFit.contain)),
          ),
        );
    Widget btn(String label, IconData icon, VoidCallback f) => OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _reading ? null : f,
          icon: _reading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon),
          label: Text(label, textAlign: TextAlign.center),
        );
    String? line;
    var good = false;
    if (a != null) {
      if (!numOk) {
        line = '✗ Could not read the Aadhaar number — take a clear, straight photo';
      } else if (_aadhaarBothSides) {
        good = true;
        line = '✓ Aadhaar front + back received (number XXXX XXXX ${num.substring(num.length - 4)})';
      } else if (b != null) {
        line = '✗ Could not read the address — take a clearer photo of the BACK side';
      } else {
        line = '✓ One side received — now add the $missing too';
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (a != null) Row(children: [pic(a), if (b != null) ...[const SizedBox(width: 6), pic(b)]]),
      if (line != null)
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 4),
          child: Text(line,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: good ? _green : (missing.isNotEmpty && numOk ? Colors.orange.shade800 : _red))),
        ),
      const SizedBox(height: 6),
      btn(a == null ? 'Add photo of your Aadhaar card — FRONT and BACK (optional)' : 'Change Aadhaar photo',
          a == null ? Icons.add_a_photo_rounded : Icons.cameraswitch_rounded, () => _pickPhoto(true)),
      if (a != null && (b != null || !_aadhaarBothSides)) ...[
        const SizedBox(height: 6),
        btn(b == null ? 'Add Aadhaar ${missing.isEmpty ? 'other side' : missing}' : 'Change 2nd Aadhaar photo',
            b == null ? Icons.add_a_photo_rounded : Icons.cameraswitch_rounded, () => _pickPhoto(true, second: true)),
      ],
      if (a != null || b != null)
        TextButton.icon(
          key: const ValueKey('remove-aadhaar'),
          onPressed: _reading ? null : () => _removeIdPhotos(aadhaar: true),
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Remove Aadhaar photos (Aadhaar is optional)'),
        ),
    ]);
  }

  /// A valid GST number is filled in (it may still be checking).
  bool get _hasGst => gstValid(_gst.text);

  /// Which ID this sign-up uses: GST, else Aadhaar, else PAN, else none.
  /// Owner 7-Dec-2026: Aadhaar is OPTIONAL ("daalna hai to daalo, nahi to mat daalo") — the
  /// shop judges by location. Without GST the business proof stays compulsory.
  String get _idUsed {
    if (_hasGst) return 'gst';
    if (_aadhaarPhoto != null || _aadhaarPhoto2 != null) return 'aadhaar';
    if (_panPhoto != null) return 'pan';
    return 'none';
  }

  /// Owner 7-Dec-2026: an optional card photo that cannot be read must never trap the customer.
  void _removeIdPhotos({required bool aadhaar}) {
    setState(() {
      if (aadhaar) {
        _aadhaarPhoto = null;
        _aadhaarPhoto2 = null;
        _aadhaar.text = '';
      } else {
        _panPhoto = null;
        if (!_hasGst) _pan.text = '';
      }
      _photoErr = null;
    });
  }

  /// PAN / Aadhaar card photo; the number is read from it on the phone.
  Widget _idPhoto({required bool aadhaar}) {
    final ph = aadhaar ? _aadhaarPhoto : _panPhoto;
    final num = aadhaar ? _aadhaar.text : _pan.text;
    final ok = aadhaar ? aadhaarValid(num) : panValid(num);
    final what = aadhaar ? 'Aadhaar card (side with your address)' : 'PAN card';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (ph != null)
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(color: kLinen, height: 140, child: Image.memory(ph.jpg, fit: BoxFit.contain)),
        ),
      if (ph != null)
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 4),
          child: Text(
              ok
                  ? '✓ ${aadhaar ? 'Aadhaar' : 'PAN'} number read: ${aadhaar ? 'XXXX XXXX ${num.substring(num.length - 4)}' : num}'
                  : '✗ Could not read the ${aadhaar ? 'Aadhaar' : 'PAN'} number — take a clear, straight photo',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: ok ? _green : _red)),
        ),
      const SizedBox(height: 6),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: _reading ? null : () => _pickPhoto(aadhaar),
        icon: _reading
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(ph == null ? Icons.add_a_photo_rounded : Icons.cameraswitch_rounded),
        label: Text(ph == null ? 'Add photo of your $what (optional)' : 'Change ${aadhaar ? 'Aadhaar' : 'PAN'} photo',
            textAlign: TextAlign.center),
      ),
      if (ph != null)
        TextButton.icon(
          key: ValueKey(aadhaar ? 'remove-aadhaar-1' : 'remove-pan'),
          onPressed: _reading ? null : () => _removeIdPhotos(aadhaar: aadhaar),
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text('Remove ${aadhaar ? 'Aadhaar' : 'PAN'} photo (optional)'),
        ),
    ]);
  }

  // ───────────────────────── submit ─────────────────────────

  String? _idError() {
    if (!_india) return null;
    final g = _norm(_gst.text);
    if (g.isNotEmpty && !gstValid(g)) {
      return 'GST number should be 15 characters — correct it, or clear it and use PAN / Aadhaar.';
    }
    switch (_idUsed) {
      case 'gst':
        if (_gstChecking) return 'Please wait — checking your GST number…';
        if (!_gstOk) return 'This GST number could not be verified — correct it, or clear it and use PAN / Aadhaar.';
        return null;
      case 'aadhaar':
        // Owner 7-Dec-2026: Aadhaar is optional — only a photo that WAS added must be readable
        // (one side is enough; the shop sees which side came).
        if (!aadhaarValid(_aadhaar.text)) {
          return 'Could not read the Aadhaar number — take a clear, straight photo, or remove it (Aadhaar is optional).';
        }
        if (_panPhoto != null && !panValid(_pan.text)) return 'Could not read the PAN card — take a clear photo, or remove it (PAN is optional).';
        return null;
      case 'pan':
        if (!panValid(_pan.text)) return 'Could not read the PAN card — take a clear photo, or remove it (PAN is optional).';
        return null;
    }
    return null; // 'none': no card at all is fine (owner 7-Dec-2026)
  }

  Widget _cardBox() {
    final ph = _cardPhoto;
    Widget choice(String k, IconData icon, String title, String sub) {
      final on = _proofKind == k;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() {
            _proofKind = k;
            _bizErr = null;
          }),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: on ? const Color(0xFFE8F5E9) : null,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? _green : kHairline, width: on ? 2 : 1),
            ),
            child: Row(children: [
              Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: on ? _green : Colors.black45),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(sub, style: const TextStyle(fontSize: 12.5, height: 1.35, color: Colors.black54)),
                ]),
              ),
              Icon(icon, color: Colors.black45),
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Your business *', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _dark)),
        const SizedBox(height: 8),
        choice('existing', Icons.storefront_rounded, 'Existing business',
            'Send a photo — shop with its board, your visiting card, or any bill / purchase bill in your name.'),
        choice('startup', Icons.videocam_rounded, 'New startup',
            'Record a live video (up to 1 minute) telling us about yourself and your business plan.'),
        if (_proofKind == 'existing') ...[
          if (ph != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(color: kLinen, height: 150, child: Image.memory(ph.jpg, fit: BoxFit.contain)),
              ),
            ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _reading ? null : () => _pickPhoto(false, card: true),
            icon: Icon(ph == null ? Icons.add_a_photo_rounded : Icons.cameraswitch_rounded),
            label: Text(ph == null ? 'Add business photo *' : 'Change photo', textAlign: TextAlign.center),
          ),
        ],
        if (_proofKind == 'startup')
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _reading || _sending ? null : _pickProofVideo,
            icon: Icon(_proofVideo == null ? Icons.videocam_rounded : Icons.check_circle_rounded,
                color: _proofVideo == null ? null : _green),
            label: Text(
                _proofVideo == null
                    ? 'Record live video (up to 1 minute) *'
                    : 'Video recorded (${(_proofVideoBytes / 1048576).toStringAsFixed(1)} MB) — tap to record again',
                textAlign: TextAlign.center),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _bizNote,
          maxLines: 2,
          decoration: _dec('Anything to tell us about your business? (optional)'),
        ),
      ]),
    );
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final okFields = _formKey.currentState?.validate() ?? false;
    final idErr = _idError();
    final bizErr = !_needCard
        ? null
        : _proofKind == null
            ? 'Please choose: Existing business or New startup.'
            : (_proofKind == 'existing' && _cardPhoto == null)
                ? 'Please add a business photo.'
                : (_proofKind == 'startup' && _proofVideo == null)
                    ? 'Please record your live video.'
                    : null;
    setState(() {
      _photoErr = idErr;
      _bizErr = bizErr;
      _error = null;
    });
    if (!okFields || idErr != null || bizErr != null) {
      setState(() => _error = idErr ?? bizErr ?? 'Please fill the boxes marked in red.');
      return;
    }
    if (_india && _pinNotFound) {
      setState(() => _error = 'This pincode does not exist — please correct it.');
      return;
    }
    String kycDoc = '', taxId = '';
    _KycPhoto? photo;
    if (_india) {
      final used = _idUsed;
      if (used == 'gst') {
        kycDoc = 'gst';
        taxId = _norm(_gst.text);
      } else if (used == 'pan') {
        kycDoc = 'pan';
        taxId = _norm(_pan.text);
        photo = _panPhoto;
      } else if (used == 'aadhaar') {
        kycDoc = 'aadhaar';
        taxId = _aadhaar.text.replaceAll(RegExp(r'\D'), '');
        photo = _aadhaarPhoto ?? _aadhaarPhoto2;
      }
      // 'none' (owner 7-Dec-2026): no card — kycDoc / taxId stay empty, the server judges by location
    }
    final cust = <String, dynamic>{
      'contact': _contact.text.trim(),
      'billName': _bill.text.trim().toUpperCase(),
      'businessType': (_india && _hasGst) ? 'gst_business' : (_proofKind == 'startup' ? 'new_startup' : 'existing_business'),
      if (_india && !_hasGst && _panPhoto != null && panValid(_pan.text)) 'pan': _norm(_pan.text),
      if (_bizNote.text.trim().isNotEmpty) 'bizNote': _bizNote.text.trim(),
      'address': _address.text.trim(),
      'pincode': _india ? _pin.text.trim() : _pin.text.trim().toUpperCase(),
      'bookingPlace': _place.text.trim().toUpperCase(),
      'transport': _india ? _transport.text.trim().toUpperCase() : '',
      'taxId': taxId,
      'country': _india ? 'India' : _country,
      if (kycDoc.isNotEmpty) 'kycDoc': kycDoc,
    };
    // Owner 15-Oct: shop location once (optional — no never blocks).
    final loc = await ShopLocation.ask(context);
    if (!mounted) return;
    cust['loc'] = loc ?? {'denied': true};
    setState(() => _sending = true);
    try {
      final abroadMobile = widget.abroad ? (OrderService.normalizeForeignMobile(_mobileAbroad.text) ?? '') : '';
      if (widget.abroad) cust['mobile'] = abroadMobile;
      String? videoPath;
      if (_needCard && _proofKind == 'startup' && _proofVideo != null) {
        setState(() => _uploadMsg = 'Uploading your video… 0%');
        videoPath = await AccountService.uploadProofVideo(widget.code, _proofVideo!.path,
            onProgress: (f) {
          if (mounted) setState(() => _uploadMsg = 'Uploading your video… ${(f * 100).round()}%');
        });
        if (mounted) setState(() => _uploadMsg = null);
        if (videoPath == null) {
          if (mounted) setState(() => _error = 'The video could not be uploaded — check your internet and try again.');
          return;
        }
      }
      final d = await (widget.abroad ? AccountService.signupAbroad(abroadMobile, cust) : AccountService.signup(widget.code, {
        if (videoPath != null) 'proofVideo': videoPath,
        ...cust,
        if (photo != null) 'kycImage': base64Encode(photo.jpg),
        if (photo != null) 'kycText': [photo.text, if (kycDoc == 'aadhaar' && _aadhaarPhoto2 != null) _aadhaarPhoto2!.text].join('\n'),
        if (kycDoc == 'aadhaar' && _aadhaarPhoto != null && _aadhaarPhoto2 != null) 'kycImage2': base64Encode(_aadhaarPhoto2!.jpg),
        // Owner 15-Oct: the optional PAN photo goes to the group too.
        if (_india && !_hasGst && kycDoc != 'pan' && _panPhoto != null && panValid(_pan.text)) 'panImage': base64Encode(_panPhoto!.jpg),
        if (_needCard && _proofKind == 'existing' && _cardPhoto != null) 'cardImage': base64Encode(_cardPhoto!.jpg),
        if (_needCard && _proofKind == 'existing' && _cardPhoto != null) 'cardText': _cardPhoto!.text,
      }));
      if (!mounted) return;
      if (d == null) {
        setState(() => _error = 'No internet — please check your connection and try again.');
        return;
      }
      if (d['ok'] != true) {
        setState(() => _error = '${d['error'] ?? 'Could not send your details. Please try again.'}');
        return;
      }
      await widget.onResult('${d['status'] ?? 'pending'}', cust);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not send your details. Please try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ───────────────────────── UI ─────────────────────────

  InputDecoration _dec(String label, {String? hint, String? helper, Color? helperColor, Widget? suffix}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
        helperStyle: helperColor == null
            ? null
            : TextStyle(color: helperColor, fontWeight: FontWeight.w700),
        suffixIcon: suffix,
      );

  String? _need(String? v, int n, String msg) => (v ?? '').trim().length < n ? msg : null;

  @override
  Widget build(BuildContext context) {
    String? pinHelper;
    Color? pinColor;
    if (_pinChecking) {
      pinHelper = 'Checking pincode…';
    } else if (_pinNotFound) {
      pinHelper = '✗ This pincode does not exist';
      pinColor = _red;
    } else if (_pinInfo != null) {
      pinHelper = '📍 ${_pinInfo!.label}';
      pinColor = _green;
    }
    String? placeHelper;
    Color? placeColor;
    final info = _pinInfo;
    if (info != null && _place.text.trim().isNotEmpty) {
      if (OrderService.placeMatches(_place.text, info)) {
        placeHelper = '✓ Matches pincode (${info.label})';
        placeColor = _green;
      } else {
        placeHelper = '⚠ Pincode is ${info.label} — please check';
        placeColor = Colors.orange.shade800;
      }
    }
    final tGst = _transport.text.trim().isEmpty ? null : _tInfo?.gstOf(_transport.text);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _sending ? null : widget.onBack),
        title: const UText('Sign up'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 30),
            children: [
              widget.header,
              if (widget.mobileLabel.isNotEmpty)
                Text('✓ Verified: ${widget.mobileLabel}',
                    style: const TextStyle(color: _green, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text('New customer — please fill your details. B.B Synthetics will approve your account.',
                  style: TextStyle(fontSize: 14, height: 1.4)),
              const SizedBox(height: 10),
              // Owner 15-Oct: help video — how to fill the details.
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                icon: const Icon(Icons.play_circle_fill_rounded, color: Colors.red),
                label: const Text('WATCH VIDEO: HOW TO SIGN UP', style: TextStyle(fontWeight: FontWeight.w800)),
                onPressed: () async {
                  final p = await SharedPreferences.getInstance();
                  await Tutorial.refresh(p, withRegionFallback(Dio()));
                  if (!context.mounted) return;
                  await Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const TutorialScreen(signup: true)));
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _bill,
                textCapitalization: TextCapitalization.characters,
                decoration: _dec('Bill name *', hint: 'Firm / party name'),
                validator: (v) => _need(v, 2, 'Enter bill name'),
              ),
              const SizedBox(height: 14),
              if (_india) ...[
                // Owner 14-Oct: three boxes — GST, PAN, Aadhaar. One is enough.
                // Owner 7-Dec-2026: Aadhaar / PAN are optional now.
                const Text('Your GST number',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _dark)),
                const SizedBox(height: 4),
                const Text('GST number fills your details by itself. No GST? An Aadhaar or PAN card photo is optional.',
                    style: TextStyle(fontSize: 12.5, color: Colors.black54)),
                const SizedBox(height: 10),
                TextField(
                  controller: _gst,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [LengthLimitingTextInputFormatter(20)],
                  decoration: _dec('GST number', hint: '15 characters, e.g. 24ABCDE1234F1Z5'),
                ),
                if (_gstNote == null && idHint('gst', _gst.text) != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(idHint('gst', _gst.text)!,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: _red)),
                  ),
                if (_gstNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(_gstNote!,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _gstChecking ? Colors.black54 : (_gstOk ? _green : _red))),
                  ),
                const SizedBox(height: 12),
                if (!_hasGst) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No GST? Aadhaar card photos (front and back) — optional. PAN — optional:',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  _aadhaarPhotos(),
                  const SizedBox(height: 10),
                  _idPhoto(aadhaar: false),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Card photos are used only to verify you and are deleted after approval.',
                        style: TextStyle(fontSize: 12.5, color: Colors.black54)),
                  ),
                ],
                if (_photoErr != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_photoErr!, style: const TextStyle(color: _red, fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(height: 16),
              ],
              const SizedBox(height: 8),
              TextFormField(
                controller: _address,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.words,
                decoration: _dec(_india ? 'Address *' : 'Address with postal / ZIP code *'),
                validator: (v) => _need(v, 5, _india ? 'Enter full address' : 'Enter your address with postal / ZIP code'),
              ),
              const SizedBox(height: 12),
              if (_india) ...[
                TextFormField(
                  controller: _pin,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: _dec('Pincode *', helper: pinHelper, helperColor: pinColor),
                  validator: (v) => OrderService.validatePincode(v ?? '', india: true),
                ),
                const SizedBox(height: 12),
              ],
              // Owner 20-Oct: no postal box outside India — it goes inside the address.
              if (false) ...[
                TextFormField(
                  controller: _pin,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9 \-]')),
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: _dec('Postal / ZIP code *', hint: 'e.g. 00000, SW1A 1AA'),
                  validator: (v) => (v ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length < 3
                      ? 'Enter your postal / ZIP code'
                      : null,
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _place,
                textCapitalization: TextCapitalization.characters,
                decoration: _dec(_india ? 'City / Booking place *' : 'Destination city *',
                    hint: _india ? 'City where goods are booked' : 'Your city',
                    helper: placeHelper,
                    helperColor: placeColor),
                validator: (v) => _need(v, 2, _india ? 'Enter booking place' : 'Enter your city'),
              ),
              const SizedBox(height: 12),
              if (widget.abroad) ...[
                TextFormField(
                  controller: _mobileAbroad,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+ \-]')),
                    LengthLimitingTextInputFormatter(20),
                  ],
                  decoration: _dec('Mobile / WhatsApp number with country code *', hint: 'e.g. 971 50 123 4567'),
                  validator: (v) {
                    final m = OrderService.normalizeForeignMobile(v ?? '');
                    if (m == null) return 'Enter your full number with country code';
                    if (m.startsWith('91') && m.length == 12) return 'Indian numbers log in with WhatsApp';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (!_india)
                DropdownButtonFormField<String>(
                  key: ValueKey('signup-country-$_country'),
                  initialValue: OrderService.countries.contains(_country) ? _country : 'Other',
                  isExpanded: true,
                  decoration: _dec('Country *'),
                  items: [
                    for (final c in OrderService.countries)
                      if (c != 'India') DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _country = v ?? 'Other'),
                ),
              if (_india) ...[
                _TransportBox(
                  controller: _transport,
                  focusNode: _transportFocus,
                  options: _transports,
                  info: _tInfo,
                  place: _place.text,
                  decoration: _dec('Transport name *',
                      hint: 'Type and choose from the list',
                      suffix: const Icon(Icons.local_shipping_outlined)),
                  validator: (v) => _need(v, 2, 'Choose your transport') ??
                      (TransportInfo.ok(_tInfo, _transports, v ?? '') ? null : 'Please choose your transport from the list'),
                ),
                if (tGst != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text('✓ GST no. of this transport: $tGst',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1B5E20))),
                  ),
                _usualTransports(),
              ],
              // Owner 15-Oct: no business-type question; without GST a business proof photo.
              if (_needCard) ...[
                const SizedBox(height: 18),
                _cardBox(),
                if (_bizErr != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Text(_bizErr!, style: const TextStyle(color: _red, fontWeight: FontWeight.w700)),
                  ),
              ],
              const SizedBox(height: 14),
              if (_uploadMsg != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_uploadMsg!, textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _red, fontWeight: FontWeight.w700)),
                ),
              _BigButton(
                label: 'Submit',
                icon: Icons.check_circle_outline_rounded,
                color: _green,
                busy: _sending,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Transports the shop's parties use for the typed city — tap to choose.
  Widget _usualTransports() {
    // Owner 14-Oct: same as the order form — suggestions stay even when a
    // transport is typed, plus where our parties use the typed one.
    final usual = _tInfo?.forPlace(_place.text) ?? const <(String, int)>[];
    final typed = _transport.text.trim();
    final goes = typed.isEmpty ? const <(String, int)>[] : (_tInfo?.placesOf(typed) ?? const <(String, int)>[]);
    if (usual.isEmpty && goes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (goes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('Our parties use it for: ${goes.take(8).map((e) => e.$1).join(', ')}',
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ),
        if (usual.isNotEmpty)
        Text('Suggestion of transports going to ${_place.text.trim().toUpperCase()} — tap to choose:',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final e in usual.take(8))
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(e.$1, style: const TextStyle(fontSize: 12)),
              onPressed: () {
                _transport.text = e.$1;
                _transportFocus.unfocus();
              },
            ),
        ]),
      ]),
    );
  }
}

/// Searchable transport picker that also accepts a typed name, GST no.
/// beside each name (same as the order form's).
class _TransportBox extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> options;
  final InputDecoration decoration;
  final FormFieldValidator<String>? validator;
  final TransportInfo? info;
  final String place;
  const _TransportBox({
    required this.controller,
    required this.focusNode,
    required this.options,
    required this.decoration,
    this.validator,
    this.info,
    this.place = '',
  });

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: focusNode,
      optionsBuilder: (v) {
        final q = v.text.trim().toUpperCase();
        // Owner 16-Oct: pick-only list (GST transporters + COURIER + TRAVELS).
        final options = info?.choices(this.options) ?? this.options;
        if (q.isEmpty) {
          final usual = [for (final e in info?.forPlace(place) ?? const <(String, int)>[]) e.$1];
          final ok = usual.where(options.contains).toList();
          return [...ok, ...options.where((o) => !ok.contains(o))].take(40);
        }
        return TransportInfo.search(options, q);
      },
      fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextFormField(
        controller: ctrl,
        focusNode: focus,
        textCapitalization: TextCapitalization.characters,
        decoration: decoration,
        validator: validator,
        onFieldSubmitted: (_) => onSubmit(),
      ),
      optionsViewBuilder: (context, onSelected, opts) {
        final list = opts.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: 260, maxWidth: MediaQuery.of(context).size.width - 36),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final g = info?.gstOf(list[i]);
                  return ListTile(
                    dense: true,
                    title: Text(list[i]),
                    subtitle: g != null
                        ? Text('GST $g',
                            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1B5E20)))
                        : null,
                    onTap: () => onSelected(list[i]),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
