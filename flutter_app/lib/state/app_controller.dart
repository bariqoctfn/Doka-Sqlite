import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../services/auth_service.dart';
import '../services/biometric_service.dart';
import '../services/secure_store.dart';
import '../i18n/strings.dart';
import 'auth_state.dart';

class AppController extends ChangeNotifier {
  final AuthService auth;
  final SecureStore store;
  final BiometricService biometric;

  AuthState _state = const AuthState();
  ScreenId _screen = ScreenId.splash;
  bool _loading = false;
  String? _resetEmail; // for forgot flow
  String _forgotMode = 'pin'; // 'pin' | 'password'
  String _language = 'Indonesia'; // 'Indonesia' | 'English'

  AppController({required this.auth, required this.store, BiometricService? biometric})
      : biometric = biometric ?? BiometricService();

  AuthState get state => _state;
  ScreenId get screen => _screen;
  bool get loading => _loading;
  String? get resetEmail => _resetEmail;
  String get language => _language;

  static const _userKey = 'doka_user';
  static const _pinKey = 'doka_pin'; // legacy (global) key, dipakai untuk migrasi
  static const _langKey = 'doka_lang';

  String _normalizeAccount(String? value) => (value ?? '').trim().toLowerCase();

  String? _pinKeyForUser(User? user) {
    final email = _normalizeAccount(user?.email);
    if (email.isNotEmpty) return 'doka_pin_email_$email';
    final username = _normalizeAccount(user?.username);
    if (username.isNotEmpty) return 'doka_pin_user_$username';
    return null;
  }

  Future<PinState> _loadPinForUser(User? user) async {
    final key = _pinKeyForUser(user);
    if (key != null) {
      final raw = await store.get(key);
      if (raw != null && raw.isNotEmpty) {
        try {
          return PinState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {}
      }
      // Migrasi dari PIN global lama (sebelum PIN per-akun)
      final legacyRaw = await store.get(_pinKey);
      if (legacyRaw != null && legacyRaw.isNotEmpty) {
        try {
          final legacy = PinState.fromJson(jsonDecode(legacyRaw) as Map<String, dynamic>);
          await store.set(key, jsonEncode(legacy.toJson()));
          return legacy;
        } catch (_) {}
      }
      return const PinState();
    }
    final legacyRaw = await store.get(_pinKey);
    if (legacyRaw != null && legacyRaw.isNotEmpty) {
      try {
        return PinState.fromJson(jsonDecode(legacyRaw) as Map<String, dynamic>);
      } catch (_) {}
    }
    return const PinState();
  }

  Future<void> _savePinForUser(User? user, PinState pin) async {
    final key = _pinKeyForUser(user);
    if (key != null) {
      await store.set(key, jsonEncode(pin.toJson()));
      // bersihkan key global lama agar tidak dipakai lintas akun
      await store.remove(_pinKey);
    } else {
      await store.set(_pinKey, jsonEncode(pin.toJson()));
    }
  }

  Future<void> init() async {
    // Load persisted user and pin (PIN per akun)
    final userRaw = await store.get(_userKey);
    final langRaw = await store.get(_langKey);
    User? user;
    PinState pin = const PinState();
    if (userRaw != null && userRaw.isNotEmpty) {
      try {
        user = User.fromJson(jsonDecode(userRaw) as Map<String, dynamic>);
      } catch (_) {}
    }
    pin = await _loadPinForUser(user);
    if (langRaw != null && langRaw.isNotEmpty) {
      _language = langRaw;
      S.langCode = _language == 'English' ? 'en' : 'id';
    }
    _state = _state.copyWith(user: user, pin: pin, session: 'loggedOut', clearMessage: true, clearPinDraft: true);
    notifyListeners();

    // splash min 2200ms then route
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    _resolveInitialRoute();
  }

  void _resolveInitialRoute() {
    if (_state.pin.enabled && _state.user != null) {
      _go(ScreenId.pinLogin);
    } else {
      _go(ScreenId.login);
    }
  }

  void _go(ScreenId screen, {AuthState? newState}) {
    if (newState != null) _state = newState;
    _screen = screen;
    notifyListeners();
  }

  void _setLoading(bool v) {
    _loading = v;
    notifyListeners();
  }

  Future<void> _persistUserAndPin() async {
    try {
      if (_state.user != null) {
        await store.set(_userKey, jsonEncode(_state.user!.toJson()));
      } else {
        await store.remove(_userKey);
      }
      await _savePinForUser(_state.user, _state.pin);
    } catch (_) {
      // Best-effort persistence for prototype; don't block auth flow.
    }
  }

  // --- Navigation helpers ---
  void goToLogin() {
    _state = _state.copyWith(clearMessage: true);
    _go(ScreenId.login);
  }

  void goToRegister() {
    _state = _state.copyWith(clearMessage: true);
    _go(ScreenId.register);
  }

  void goToForgotEmail({String mode = 'pin'}) {
    _forgotMode = mode;
    _state = _state.copyWith(pinOrigin: 'forgot', clearMessage: true);
    _go(ScreenId.forgotEmail);
  }

  void goToPinAsk() {
    _state = _state.copyWith(pinOrigin: 'register', clearMessage: true);
    _go(ScreenId.pinAsk);
  }

  void goToPinSet({String? origin}) {
    _state = _state.copyWith(
      pinOrigin: origin ?? _state.pinOrigin,
      clearPinDraft: true,
      clearMessage: true,
    );
    _go(ScreenId.pinSet);
  }

  void goToHome() {
    _state = _state.copyWith(session: 'active', clearMessage: true, clearPinDraft: true);
    _go(ScreenId.home);
  }

  void lockApp() {
    _state = _state.copyWith(session: 'loggedOut', clearMessage: true, clearPinDraft: true);
    _go(ScreenId.splash);
    // re-resolve after splash delay
    Future<void>.delayed(const Duration(milliseconds: 2200), _resolveInitialRoute);
  }

  // --- Auth actions ---
  Future<String?> login(String identifier, String password) async {
    final id = identifier.trim();
    final pw = password;
    if (id.isEmpty) return 'Periksa kolom: User / Email';
    if (pw.isEmpty) return 'Periksa kolom: Password';
    _setLoading(true);
    try {
      final user = await auth.login(id, pw);
      final pin = await _loadPinForUser(user);
      _state = _state.copyWith(user: user, pin: pin, session: 'active', clearMessage: true, clearPinDraft: true);
      await _persistUserAndPin();
      _loading = false;
      _go(ScreenId.home);
      return null;
    } on AuthException catch (e) {
      _loading = false;
      notifyListeners();
      return e.message == 'User/Email atau password salah'
          ? 'User/Email atau password salah'
          : e.message;
    } catch (e) {
      _loading = false;
      notifyListeners();
      return 'Terjadi kesalahan: $e';
    }
  }

  Future<String?> register({
    required String fullName,
    required String username,
    required String email,
    required String password,
  }) async {
    if (fullName.trim().isEmpty) return 'Periksa kolom: Full Name';
    if (username.trim().isEmpty) return 'Periksa kolom: User';
    if (email.trim().isEmpty) return 'Periksa kolom: Email';
    final emailOk = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());
    if (!emailOk) return 'Periksa kolom: Email';
    if (password.isEmpty) return 'Periksa kolom: Password (min. 6 karakter)';
    if (password.length < 6) return 'Periksa kolom: Password (min. 6 karakter)';
    _setLoading(true);
    try {
      final user = await auth.register(
        fullName: fullName,
        username: username,
        email: email,
        password: password,
      );
      // Akun baru: PIN mulai dari kosong (PIN per-akun)
      final pin = await _loadPinForUser(user);
      _state = _state.copyWith(
        user: user,
        pin: pin.enabled ? pin : const PinState(),
        session: 'active',
        pinOrigin: 'register',
        clearMessage: true,
        clearPinDraft: true,
      );
      await _persistUserAndPin();
      _loading = false;
      _go(ScreenId.pinAsk);
      return null;
    } on AuthException catch (e) {
      _loading = false;
      notifyListeners();
      return e.message;
    } catch (e) {
      _loading = false;
      notifyListeners();
      return 'Terjadi kesalahan: $e';
    }
  }

  // --- PIN actions ---
  void clearPinMessage() {
    if (_state.message != null) {
      _state = _state.copyWith(clearMessage: true);
      notifyListeners();
    }
  }

  Future<void> submitPin(String pin) async {
    final mode = pinModeOf(_screen);
    if (mode == PinMode.create) {
      _state = _state.copyWith(pinDraft: pin, clearMessage: true);
      _go(ScreenId.pinConfirm);
      return;
    }

    if (mode == PinMode.confirm) {
      if (pin == _state.pinDraft) {
        final newPin = PinState(enabled: true, hash: hashPin(pin));
        _state = _state.copyWith(
          pin: newPin,
          clearPinDraft: true,
          session: 'active',
          clearMessage: true,
        );
        await _persistUserAndPin();
        _go(ScreenId.home);
      } else {
        _state = _state.copyWith(
          clearPinDraft: true,
          message: 'PIN tidak sama, ulangi dari awal',
        );
        _go(ScreenId.pinSet);
      }
      return;
    }

    // login mode
    final ok = verifyPinHash(pin, _state.pin.hash);
    if (ok) {
      _state = _state.copyWith(session: 'active', clearMessage: true);
      _go(ScreenId.home);
    } else {
      _state = _state.copyWith(message: 'PIN salah, coba lagi');
      notifyListeners();
    }
  }

  Future<bool> isBiometricSettingEnabled() async {
    final v = await store.get('doka_bio');
    return v == '1';
  }

  Future<bool> isBiometricAvailable() async {
    return biometric.isAvailable();
  }

  Future<void> biometricLogin() async {
    if (_screen != ScreenId.pinLogin) return;
    if (!_state.pin.enabled) return;
    final enabled = await isBiometricSettingEnabled();
    if (!enabled) {
      _state = _state.copyWith(message: S.langCode == 'en' ? 'Biometric is not enabled in settings.' : 'Biometrik belum diaktifkan di pengaturan.');
      notifyListeners();
      return;
    }
    final ok = await biometric.authenticate(
      reason: S.langCode == 'en' ? 'Verify fingerprint to sign in to DOKA' : 'Verifikasi sidik jari untuk masuk ke DOKA',
    );
    if (ok) {
      _state = _state.copyWith(session: 'active', clearMessage: true);
      _go(ScreenId.home);
    } else {
      _state = _state.copyWith(message: S.langCode == 'en' ? 'Biometric verification failed.' : 'Verifikasi sidik jari gagal.');
      notifyListeners();
    }
  }

  Future<void> switchAccount() async {
    // Disable PIN (hapus hash), logout -> login
    _state = _state.copyWith(
      pin: const PinState(enabled: false, hash: null),
      session: 'loggedOut',
      clearPinDraft: true,
      clearMessage: true,
      clearPinOrigin: true,
    );
    await _persistUserAndPin();
    _go(ScreenId.login);
  }

  Future<void> logout() async {
    _state = _state.copyWith(
      session: 'loggedOut',
      clearPinDraft: true,
      clearMessage: true,
      clearPinOrigin: true,
    );
    await _persistUserAndPin();
    _go(ScreenId.login);
  }

  /// Delete current account (local record) and clear session/PIN.
  Future<void> deleteAccount() async {
    final email = _state.user?.email;
    final pinKey = _pinKeyForUser(_state.user);
    if (email != null && email.isNotEmpty) {
      try { await auth.deleteAccount(email); } catch (_) {}
    }
    _state = const AuthState(session: 'loggedOut');
    await store.remove(_userKey);
    if (pinKey != null) await store.remove(pinKey);
    await store.remove(_pinKey); // legacy cleanup
    _go(ScreenId.login);
  }

  void forgotPin() {
    _state = _state.copyWith(pinOrigin: 'forgot', clearMessage: true);
    _go(ScreenId.forgotEmail);
  }

  Future<void> enablePinFromHome() async {
    _state = _state.copyWith(pinOrigin: 'home', clearMessage: true, clearPinDraft: true);
    _go(ScreenId.pinSet);
  }

  Future<void> disablePin() async {
    _state = _state.copyWith(
      pin: const PinState(enabled: false, hash: null),
      clearPinDraft: true,
      clearMessage: true,
    );
    await _persistUserAndPin();
    notifyListeners();
  }

  Future<void> updateDisplayName(String name) async {
    final u = _state.user;
    if (u == null) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final updated = User(fullName: trimmed, username: u.username, email: u.email);
    _state = _state.copyWith(user: updated);
    await _persistUserAndPin();
    notifyListeners();
  }

  Future<void> setLanguage(String lang) async {
    _language = (lang == 'English') ? 'English' : 'Indonesia';
    S.langCode = _language == 'English' ? 'en' : 'id';
    await store.set(_langKey, _language);
    notifyListeners();
  }

  Future<String?> changePassword(String oldPassword, String newPassword) async {
    final email = _state.user?.email;
    if (email == null || email.isEmpty) return S.passwordWrong;
    if (newPassword.trim().length < 6) return S.passwordTooShort;
    try {
      await auth.changePassword(email: email, oldPassword: oldPassword, newPassword: newPassword);
      return null;
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('salah') || msg.toLowerCase().contains('incorrect')) return S.passwordWrong;
      return msg.isNotEmpty ? msg : S.passwordWrong;
    }
  }

  void skipPin() {
    // keep pin disabled
    _state = _state.copyWith(session: 'active', clearMessage: true);
    _go(ScreenId.home);
  }

  Future<String?> submitResetPassword(String newPassword, String confirm) async {
    final e = _resetEmail;
    if (e == null || e.isEmpty) return 'Email tidak ditemukan. Ulangi proses lupa password.';
    if (newPassword.length < 6) return 'Password baru minimal 6 karakter.';
    if (newPassword != confirm) return 'Konfirmasi password tidak sama.';
    _setLoading(true);
    try {
      await auth.resetPassword(email: e, newPassword: newPassword);
      _loading = false;
      _forgotMode = 'pin';
      _state = _state.copyWith(clearMessage: true);
      _go(ScreenId.login);
      return null;
    } catch (e) {
      _loading = false;
      notifyListeners();
      final msg = e.toString();
      return msg.isNotEmpty ? msg : 'Gagal mereset password.';
    }
  }

  // --- Forgot PIN flow ---
  Future<String?> requestPinReset(String email) async {
    final e = email.trim();
    if (e.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      return 'Periksa kolom: Email';
    }
    _setLoading(true);
    try {
      await auth.requestPinReset(e);
      _resetEmail = e;
      _loading = false;
      _go(ScreenId.forgotOtp);
      return null;
    } catch (_) {
      _loading = false;
      notifyListeners();
      return 'Gagal mengirim permintaan. Coba lagi.';
    }
  }

  Future<String?> verifyOtp(String email, String otp) async {
    final e = email.trim();
    final code = otp.trim();
    if (e.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      return 'Periksa kolom: Email';
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(code)) {
      return 'Periksa kolom: Kode OTP';
    }
    _setLoading(true);
    try {
      final ok = await auth.verifyOtp(e, code);
      _loading = false;
      if (!ok) {
        notifyListeners();
        return 'Kode OTP salah atau kedaluwarsa';
      }
      _resetEmail = e;
      if (_forgotMode == 'password') {
        _state = _state.copyWith(clearMessage: true);
        _go(ScreenId.resetPassword);
      } else {
        _state = _state.copyWith(pinOrigin: 'forgot', clearPinDraft: true, clearMessage: true);
        _go(ScreenId.pinSet);
      }
      return null;
    } catch (e) {
      _loading = false;
      notifyListeners();
      return 'Terjadi kesalahan: $e';
    }
  }

  // Back handling
  bool handleBack() {
    switch (_screen) {
      case ScreenId.splash:
        return false; // ignore
      case ScreenId.login:
      case ScreenId.pinLogin:
      case ScreenId.home:
        return false; // let system minimize/exit
      case ScreenId.register:
      case ScreenId.forgotEmail:
        goToLogin();
        return true;
      case ScreenId.forgotOtp:
        _go(ScreenId.forgotEmail);
        return true;
      case ScreenId.resetPassword:
        _go(ScreenId.forgotOtp);
        return true;
      case ScreenId.pinSet:
        return _backFromPinSet();
      case ScreenId.pinConfirm:
        _state = _state.copyWith(clearPinDraft: true, clearMessage: true);
        _go(ScreenId.pinSet);
        return true;
      case ScreenId.pinAsk:
        // back from pinAsk -> go home (skip) is reasonable; but spec doesn't define. 
        // safer to go home without enabling.
        skipPin();
        return true;
    }
  }

  bool _backFromPinSet() {
    final origin = _state.pinOrigin;
    _state = _state.copyWith(clearPinDraft: true, clearMessage: true);
    if (origin == 'home') {
      _go(ScreenId.home);
      return true;
    } else if (origin == 'register') {
      _go(ScreenId.pinAsk);
      return true;
    } else if (origin == 'forgot') {
      _go(ScreenId.forgotOtp);
      return true;
    }
    _go(ScreenId.home);
    return true;
  }
}
