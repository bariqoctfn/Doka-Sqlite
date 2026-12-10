import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design/tokens.dart';
import 'services/auth_service.dart';
import 'services/secure_store.dart';
import 'state/app_controller.dart';
import 'state/finance_controller.dart';
import 'state/auth_state.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/pin_ask_screen.dart';
import 'screens/pin_screen.dart';
import 'screens/forgot_email_screen.dart';
import 'screens/forgot_otp_screen.dart';
import 'screens/reset_password_screen.dart';
import 'screens/home_screen.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final store = LocalSecureStore();
  final auth = MockAuthService(store);
  final controller = AppController(auth: auth, store: store);
  final finance = FinanceController(store);
  runApp(DokaApp(controller: controller, finance: finance));
}

class DokaApp extends StatefulWidget {
  final AppController controller;
  final FinanceController finance;
  const DokaApp({super.key, required this.controller, required this.finance});

  @override
  State<DokaApp> createState() => _DokaAppState();
}

class _DokaAppState extends State<DokaApp> {
  String? _boundEmail;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncUser);
    widget.controller.init();
    _syncUser();
  }

  void _syncUser() {
    final email = widget.controller.state.user?.email;
    if (email == _boundEmail) return;
    _boundEmail = email;
    // Bind finance data to the logged-in account (or guest when logged out).
    widget.finance.bindUser(email);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncUser);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DOKA',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: DColor.bg, brightness: Brightness.dark),
        scaffoldBackgroundColor: DColor.bg,
        useMaterial3: true,
        fontFamily: DFont.family,
      ),
      home: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final c = widget.controller;
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) async {
              if (didPop) return;
              final handled = c.handleBack();
              if (!handled) {
                // For screens where back should minimize/exit: allow system default
                // On web/desktop this may do nothing; on Android it exits.
                // Use Navigator.maybePop as fallback.
                final nav = Navigator.of(context);
                if (nav.canPop()) {
                  nav.pop();
                } else {
                  // SystemNavigator.pop() would exit on Android; but keep simple.
                  // On web ignore.
                }
              }
            },
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: DMotion.screenMs),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, animation) {
                final reduce = MediaQuery.of(context).disableAnimations;
                if (reduce) return child;
                final slide = Tween<Offset>(
                  begin: const Offset(0, 0.02), // ~8px on 400px height
                  end: Offset.zero,
                ).animate(animation);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: KeyedSubtree(
                key: ValueKey(c.screen),
                child: _buildScreen(c),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildScreen(AppController c) {
    switch (c.screen) {
      case ScreenId.splash:
        return const SplashScreen();
      case ScreenId.login:
        return LoginScreen(controller: c);
      case ScreenId.register:
        return RegisterScreen(controller: c);
      case ScreenId.pinAsk:
        return PinAskScreen(controller: c);
      case ScreenId.pinSet:
      case ScreenId.pinConfirm:
      case ScreenId.pinLogin:
        return PinScreen(controller: c, screenId: c.screen);
      case ScreenId.forgotEmail:
        return ForgotEmailScreen(controller: c);
      case ScreenId.forgotOtp:
        return ForgotOtpScreen(controller: c);
      case ScreenId.resetPassword:
        return ResetPasswordScreen(controller: c);
      case ScreenId.home:
        // Selalu kembali ke tab Beranda saat masuk ke tampilan utama.
        widget.finance.setTab(1);
        return HomeScreen(controller: c, finance: widget.finance);
    }
  }
}
