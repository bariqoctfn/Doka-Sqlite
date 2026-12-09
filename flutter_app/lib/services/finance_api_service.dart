import '../models/finance.dart';
import 'local_db.dart';

/// Local (offline) finance service backed by on-device SQLite.
/// Keeps the same API shape as the previous HTTP service so controllers stay unchanged.
class FinanceApiService {
  String? csrfToken; // unused in local mode, kept for compatibility
  String? userEmail;
  String? lastError;

  FinanceApiService();

  final LocalDb _db = LocalDb.instance;

  String? get _email => userEmail?.trim().toLowerCase();

  Future<FinanceData?> bootstrap() async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return null;
      final data = await _db.bootstrap(email);
      return FinanceData.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<Wallet?> saveWallet(Wallet wallet) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return null;
      final row = await _db.saveWallet(email: email, body: wallet.toJson());
      return Wallet.fromJson(row);
    } catch (e) {
      lastError = e.toString();
      return null;
    }
  }

  Future<Map<String, dynamic>?> saveTxn(Txn txn) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) { lastError = 'Email user kosong.'; return null; }
      final res = await _db.saveTxn(email: email, body: txn.toJson());
      return {
        'txn': Txn.fromJson((res['txn'] as Map).cast<String, dynamic>()),
        'wallet': Wallet.fromJson((res['wallet'] as Map).cast<String, dynamic>()),
      };
    } catch (e) {
      lastError = e.toString();
      return null;
    }
  }

  Future<Map<String, dynamic>?> updateTxn(Txn txn) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return null;
      final res = await _db.updateTxn(email: email, body: txn.toJson());
      return {
        'txn': Txn.fromJson((res['txn'] as Map).cast<String, dynamic>()),
        'wallet': Wallet.fromJson((res['wallet'] as Map).cast<String, dynamic>()),
      };
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteTxn(String id) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return false;
      await _db.deleteTxn(email: email, txnId: id);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> fetchPlan() async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return null;
      return await _db.fetchPlan(email);
    } catch (_) {
      return null;
    }
  }

  Future<bool> savePlan({required int monthlyBudget, required bool notifEnabled, required Map<String, dynamic> savings, String? budgetStartDate}) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return false;
      await _db.savePlan(email: email, monthlyBudget: monthlyBudget, notifEnabled: notifEnabled, savings: savings, budgetStartDate: budgetStartDate);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<FinanceData?> resetData() async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return null;
      final data = await _db.resetData(email);
      return FinanceData.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteWallet(String id) async {
    try {
      final email = _email;
      if (email == null || email.isEmpty) return false;
      await _db.deleteWallet(email: email, walletId: id);
      return true;
    } catch (_) {
      return false;
    }
  }
}