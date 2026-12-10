import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'services/api_cache.dart';
import 'package:app_links/app_links.dart';
import 'l10n.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'services/api_service.dart';
import 'widgets/one_time_promo_dialog.dart';
import 'services/notification_service.dart';
import 'services/lock_service.dart';
import 'theme.dart';
import 'screens/splash_screen.dart';
import 'screens/welcome_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/receipt_screen.dart';
import 'screens/register_screen.dart';
import 'screens/checkout_webview_screen.dart';

/// Used by LockScreen to log out and reset to the Login screen from
/// outside the Navigator (LockScreen is overlaid above it via
/// MaterialApp's `builder`, so `Navigator.of(context)` from inside it
/// wouldn't find this app's Navigator).
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// A notification about a transaction was tapped before the app was ready
/// to navigate (app was closed / still on the splash). The start-up gate
/// opens it as soon as the dashboard is showing.
String? pendingReceiptReference;
bool appReadyForNavigation = false;

/// Opens a transaction's receipt from a tapped notification (a push in the
/// tray, or the popup shown while the app is open).
void openReceiptFromNotification(String? reference) {
  if (reference == null || reference.isEmpty) return;
  final nav = rootNavigatorKey.currentState;
  if (appReadyForNavigation && nav != null) {
    nav.push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: reference)));
  } else {
    pendingReceiptReference = reference;
  }
}

/// One look for the whole app: round cards, round inputs, pill buttons.
ThemeData _katsinaTheme(Brightness b) {
  final base = ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xFF0F9D6B), brightness: b);
  final scheme = base.colorScheme;
  return base.copyWith(
    scaffoldBackgroundColor: b == Brightness.light ? const Color(0xFFF3F9F5) : null,
    cardTheme: CardThemeData(elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: scheme.outlineVariant.withOpacity(0.6))), margin: const EdgeInsets.symmetric(vertical: 6)),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 2)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), textStyle: const TextStyle(fontWeight: FontWeight.w700))),
    appBarTheme: AppBarTheme(centerTitle: false, scrolledUnderElevation: 0, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: scheme.onSurface)),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
  );
}

/// A katsinasub.com link opened the app before it was ready to navigate.
Uri? pendingDeepLink;

/// Links to katsinasub.com (website, referral, privacy policy, ...) open inside the app.
/// A referral link opens Register with the code already filled in.
const _linkHosts = {'katsinasub.com', 'www.katsinasub.com'};
// ONLY these pages can be opened from a link. Any other link (even to our own site) is ignored,
// so a link can never trigger an action (transfer, delete account, ...) inside the app.
const _linkPaths = {'/', '/index.php', '/register.php', '/privacy-policy.php', '/pricing.php', '/documentation.php', '/terms-and-conditions.php'};
final _refPattern = RegExp(r'^[A-Za-z0-9]{3,20}$');

Future<void> openDeepLink(Uri uri) async {
  // 1. Is it really our website? https only, our own host, no odd port, no login info in the link.
  if (uri.scheme != 'https' || !_linkHosts.contains(uri.host.toLowerCase()) || (uri.hasPort && uri.port != 443) || uri.userInfo.isNotEmpty) return;
  final path = uri.path.isEmpty ? '/' : uri.path;
  if (!_linkPaths.contains(path)) return;

  final nav = rootNavigatorKey.currentState;
  if (!appReadyForNavigation || nav == null) {
    pendingDeepLink = uri; // already checked above
    return;
  }
  // 2. A referral code is accepted only in its normal shape (letters and numbers).
  final rawRef = uri.queryParameters['ref'] ?? uri.queryParameters['referral'];
  final ref = (rawRef != null && _refPattern.hasMatch(rawRef)) ? rawRef : null;

  final loggedIn = await ApiService().isLoggedIn();
  if (!loggedIn) {
    if (path == '/register.php' || ref != null) nav.push(MaterialPageRoute(builder: (_) => RegisterScreen(referralCode: ref)));
    return;
  }
  // 3. Logged in: show the public page, rebuilt from scratch (the link's own query is dropped),
  //    in a view that cannot leave our site.
  final safe = Uri.https('katsinasub.com', path == '/' ? '' : path);
  nav.push(MaterialPageRoute(
    builder: (_) => CheckoutWebViewScreen(url: safe.toString(), title: 'KATSINASUB', lockHosts: const ['katsinasub.com', 'www.katsinasub.com']),
  ));
}

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

// Single source of truth for the push-notification channel. The server
// (api/FcmApi.php) targets this exact channel_id — if it's ever renamed
// here, it must be renamed there too, or Android silently drops
// background/terminated-app pushes instead of popping them up.
const AndroidNotificationChannel notificationChannel = AndroidNotificationChannel(
  'katsinasub_popups_v4',
  'KATSINASUB Direct Popups',
  description: 'Mafi girman matsayi na sanarwa mai pop-up.',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
  showBadge: true,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiCache.init(); // the last answers from the server, so pages open at once
  // Android 15 draws apps edge-to-edge; do it on purpose so every version looks the same.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));

  // Firebase.initializeApp() reads android/app/google-services.json (and
  // ios/Runner/GoogleService-Info.plist on iOS) automatically — see
  // MOBILE-PUSH-SETUP.md for how to generate those files. The app still
  // runs fine without them; push notifications just won't be delivered.
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundMessageHandler);

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );

    await flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      // Tapping the popup shown while the app is open (see onMessage below)
      // opens that transaction's receipt.
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        openReceiptFromNotification(response.payload);
      },
    );

    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      // Creating the channel here means it exists on the device from the
      // very first app launch onward — Android remembers it permanently
      // after that, even across app restarts, which is what lets a push
      // pop up correctly the *next* time the app isn't running at all.
      await androidPlugin.createNotificationChannel(notificationChannel);
      await androidPlugin.requestNotificationsPermission();
    }

    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    // Foreground messages don't show a system banner on their own —
    // show one manually, on this one channel, so chat replies/order
    // updates aren't silent just because the app happens to be open.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final notification = message.notification;
      final title = notification?.title ?? message.data['title'] ?? message.data['heading'];
      final body = notification?.body ?? message.data['body'] ?? message.data['message'];

      if (title != null || body != null) {
        flutterLocalNotificationsPlugin.show(
          DateTime.now().millisecondsSinceEpoch ~/ 1000,
          title ?? 'KATSINASUB',
          body ?? '',
          NotificationDetails(
            android: AndroidNotificationDetails(
              notificationChannel.id,
              notificationChannel.name,
              channelDescription: notificationChannel.description,
              icon: '@mipmap/ic_launcher',
              importance: Importance.max,
              priority: Priority.max,
              ticker: 'New Notification',
              playSound: true,
              enableVibration: true,
              category: AndroidNotificationCategory.reminder,
              visibility: NotificationVisibility.public,
              styleInformation: BigTextStyleInformation(body ?? ''),
            ),
          ),
          payload: message.data['reference']?.toString(),
        );
      }
    });

    // Tapping a push notification about a specific transaction (a
    // refund, a status change, etc.) opens that transaction's receipt
    // directly — same behaviour as tapping it in the in-app
    // Notifications list. Covers both "app was backgrounded" (tapped
    // just now) and "app was fully closed" (tapped to launch it).
    void handlePushTap(RemoteMessage message) {
      openReceiptFromNotification(message.data['reference']?.toString());
    }

    FirebaseMessaging.onMessageOpenedApp.listen(handlePushTap);
    FirebaseMessaging.instance.getInitialMessage().then((message) {
      if (message != null) handlePushTap(message);
    });
  } catch (e) {
    // Firebase not configured yet — everything else in the app still works.
  }

  await AppLang.load();
  await AppTheme.load();
  runApp(const VtuApp());
}

class VtuApp extends StatefulWidget {
  const VtuApp({super.key});
  @override
  State<VtuApp> createState() => _VtuAppState();
}

/// Watches app lifecycle so the 5-minute inactivity lock (same rule as
/// the website) fires when the app comes back from the background,
/// and overlays [LockScreen] on top of whatever screen is showing —
/// without touching the Navigator stack underneath — via MaterialApp's
/// `builder`, so returning from the lock screen goes right back to
/// wherever the user was.
class _VtuAppState extends State<VtuApp> with WidgetsBindingObserver {
  Timer? _autoRefresh;
  final _bgApi = ApiService();

  // Every 60 seconds, while the app is open, the whole app's data is refreshed in the background.
  // Screens that show live data redraw by themselves when something changed.
  void _startAutoRefresh() {
    _autoRefresh?.cancel();
    _autoRefresh = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(_bgApi.refreshAll(full: false).catchError((_) => false));
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initDeepLinks();
    _startAutoRefresh();
  }

  Future<void> _initDeepLinks() async {
    try {
      final links = AppLinks();
      final first = await links.getInitialLink();
      if (first != null) openDeepLink(first);
      links.uriLinkStream.listen(openDeepLink);
    } catch (_) {}
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // AppLifecycleState.hidden (added in newer Flutter) fires in some
    // cases 'inactive'/'paused' don't — e.g. the screen being turned off
    // with the power button on some Android skins, without the app ever
    // being switched away from. Treat it as "went to background" too, so
    // the 5-minute timer still starts.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      LockService.instance.onPause();
      _autoRefresh?.cancel(); // no background refresh while the app is not on screen
    } else if (state == AppLifecycleState.resumed) {
      LockService.instance.onResume(); // fire-and-forget: it flips `locked` itself once resolved
      _startAutoRefresh();
      // Coming back after a while: bring everything up to date straight away.
      final last = ApiService.lastFullRefresh;
      if (last == null || DateTime.now().difference(last) > const Duration(seconds: 30)) {
        unawaited(_bgApi.refreshAll().catchError((_) => false));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.notifier,
      builder: (context, mode, __) => MaterialApp(
        title: 'KATSINASUB',
        debugShowCheckedModeBanner: false,
        navigatorKey: rootNavigatorKey,
        theme: _katsinaTheme(Brightness.light),
        darkTheme: _katsinaTheme(Brightness.dark),
        themeMode: mode,
        home: const _AppRoot(),
        builder: (context, child) {
          return ValueListenableBuilder<bool>(
            valueListenable: LockService.instance.locked,
            builder: (context, isLocked, _) {
              final content = Stack(children: [
                if (child != null) child,
                if (isLocked) const LockScreen(),
              ]);
              // On a tablet or a very wide phone in landscape, cap the
              // content at a normal phone-ish width and center it — so
              // forms and buttons don't stretch edge-to-edge and look
              // stray/oversized. Small and normal phone screens are
              // narrower than the cap, so this is a no-op for them.
              return LayoutBuilder(builder: (context, constraints) {
                if (constraints.maxWidth <= 600) return content;
                return Container(
                  color: Theme.of(context).colorScheme.surface,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: content,
                    ),
                  ),
                );
              });
            },
          );
        },
      ),
    );
  }
}

/// Shows the branded splash first, then — once it finishes — checks
/// whether a login session is already saved and goes straight to the
/// dashboard if so, otherwise to Login. Either way, once we know a
/// session exists, register this device for push notifications.
class _AppRoot extends StatefulWidget {
  const _AppRoot();
  @override
  State<_AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<_AppRoot> {
  bool _showSplash = true;

  @override
  Widget build(BuildContext context) {
    if (_showSplash) {
      return SplashScreen(onFinished: () => setState(() => _showSplash = false));
    }
    return const _StartupGate();
  }
}

class _StartupGate extends StatefulWidget {
  const _StartupGate();
  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  final _api = ApiService();
  bool _checking = true;
  bool _loggedIn = false;

  @override
  void initState() {
    super.initState();
    // Cold start: any "went to background" time left over from an earlier run is stale.
    LockService.instance.clearBackgroundMarker();
    _api.isLoggedIn().then((v) {
      if (!mounted) return;
      if (v) {
        final cached = _api.peekMe();
        final cachedUser = cached?['user'];
        final cachedHasPin = cachedUser is Map ? cachedUser['has_transaction_pin'] : null;
        // Lock on cold start whenever the account may have a PIN (true or
        // unknown/null before `me()` returns) unless already unlocked this session.
        if (cachedHasPin != false && !LockService.instance.sessionUnlocked) {
          LockService.instance.locked.value = true;
        }
        setState(() { _loggedIn = true; _checking = false; });
        unawaited(() async {
          try { await NotificationService().initAndRegister(); } catch (_) {}
          try {
            final me = await _api.me();
            if (me['success'] == true && !LockService.instance.sessionUnlocked) {
              LockService.instance.locked.value = me['user']?['has_transaction_pin'] == true;
              final popup = me['promo_popup'];
              if (popup is Map && mounted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && rootNavigatorKey.currentContext != null) {
                    OneTimePromoManager.maybeShow(
                      rootNavigatorKey.currentContext!,
                      Map<String, dynamic>.from(popup),
                    );
                  }
                });
              }
            }
          } catch (_) {}
        }());
      } else {
        setState(() { _loggedIn = false; _checking = false; });
      }
      // The app is now showing the dashboard/login. If a notification was
      // tapped while it was starting up, open that receipt now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        appReadyForNavigation = true;
        final link = pendingDeepLink;
        pendingDeepLink = null;
        if (link != null) openDeepLink(link);
        final ref = pendingReceiptReference;
        pendingReceiptReference = null;
        if (v && ref != null && ref.isNotEmpty) {
          rootNavigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: ref)));
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _loggedIn ? const DashboardScreen() : const WelcomeScreen();
  }
}
