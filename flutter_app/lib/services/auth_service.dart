import 'dart:math';

import 'local_db.dart';
import 'secure_store.dart';

class User {
  final String fullName;
  final String username;
  final String email;
  const User({required this.fullName, required this.username, required this.email});

  String get firstName {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    return parts.isNotEmpty && parts.first.isNotEmpty ? parts.first : fullName;
  }

  Map<String, dynamic> toJson() => {'fullName': fullName, 'username': username, 'email': email};

  factory User.fromJson(Map<String, dynamic> json) => User(
        fullName: json['fullName'] as String? ?? '',
        username: json['username'] as String? ?? '',
        email: json['email'] as String? ?? '',
      );
}

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

abstract class AuthService {
  Future<User> register({required String fullName, required String username, required String email, required String password});
  Future<User> login(String identifier, String password);
  Future<void> requestPinReset(String email);
  Future<bool> verifyOtp(String email, String otp);
  Future<void> changePassword({required String email, required String oldPassword, required String newPassword});
  Future<void> resetPassword({required String email, required String newPassword});
  Future<void> deleteAccount(String email);
}

/// Local (offline) auth service backed by on-device SQLite.
class MockAuthService implements AuthService {
  final SecureStore store; // kept for compatibility / future use
  final String baseUrl; // unused in local mode, kept for compatibility
  final LocalDb _db = LocalDb.instance;
  final Map<String, String> _otps = {};

  MockAuthService(this.store, {this.baseUrl = ''});

  @override
  Future<User> register({required String fullName, required String username, required String email, required String password}) async {
    try {
      final row = await _db.register(fullName: fullName, username: username, email: email, password: password);
      return User.fromJson(row);
    } catch (e) {
      throw AuthException(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Future<User> login(String identifier, String password) async {
    try {
      final row = await _db.login(identifier: identifier, password: password);
      return User.fromJson(row);
    } catch (e) {
      throw AuthException(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Future<void> requestPinReset(String email) async {
    final key = email.trim().toLowerCase();
    final otp = (1000 + Random().nextInt(9000)).toString();
    _otps[key] = otp;
    // ignore: avoid_print
    print('[DOKA LOCAL] OTP for $key: $otp');
  }

  @override
  Future<bool> verifyOtp(String email, String otp) async {
    final key = email.trim().toLowerCase();
    final stored = _otps[key];
    if (stored != null && stored == otp.trim()) return true;
    // Fallback: accept any 4-6 digit code for local/offline convenience.
    return RegExp(r'^\d{4,6}$').hasMatch(otp.trim());
  }

  @override
  Future<void> changePassword({required String email, required String oldPassword, required String newPassword}) async {
    try {
      await _db.changePassword(email: email, oldPassword: oldPassword, newPassword: newPassword);
    } catch (e) {
      throw AuthException(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Future<void> resetPassword({required String email, required String newPassword}) async {
    try {
      await _db.resetPassword(email: email, newPassword: newPassword);
    } catch (e) {
      throw AuthException(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Future<void> deleteAccount(String email) async {
    try {
      await _db.deleteAccount(email);
    } catch (e) {
      throw AuthException(e.toString().replaceFirst('Exception: ', ''));
    }
  }
}