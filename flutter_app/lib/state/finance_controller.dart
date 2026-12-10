import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/finance.dart';
import '../services/secure_store.dart';
import '../services/finance_api_service.dart';
import '../services/notification_service.dart';

enum SyncStatus { synced, localOnly, failed }

class SaveResult {
  final bool ok;
  final SyncStatus sync;
  final String message;
  const SaveResult({required this.ok, required this.sync, required this.message});
}

class SavingsDeposit {
  final int amount;
  final DateTime date;
  const SavingsDeposit({required this.amount, required this.date});
  Map<String, dynamic> toJson() => {'amount': amount, 'date': date.toIso8601String()};
  factory SavingsDeposit.fromJson(Map<String, dynamic> j) => SavingsDeposit(
    amount: (j['amount'] as num?)?.toInt() ?? 0,
    date: DateTime.tryParse(j['date'] as String? ?? '') ?? DateTime.now(),
  );
}

class CompletedSavingsPlan {
  final int target;
  final String period;
  final int saved;
  final DateTime completedAt;
  const CompletedSavingsPlan({required this.target, required this.period, required this.saved, required this.completedAt});
  Map<String, dynamic> toJson() => {'target': target, 'period': period, 'saved': saved, 'completedAt': completedAt.toIso8601String()};
  factory CompletedSavingsPlan.fromJson(Map<String, dynamic> j) => CompletedSavingsPlan(
    target: (j['target'] as num?)?.toInt() ?? 0,
    period: j['period'] as String? ?? 'Bulanan',
    saved: (j['saved'] as num?)?.toInt() ?? 0,
    completedAt: DateTime.tryParse(j['completedAt'] as String? ?? '') ?? DateTime.now(),
  );
}

class SavingsPlan {
  final int target; // target tabungan total
  final String period; // Harian/Mingguan/Bulanan
  final int saved; // total akumulasi tabungan
  final int periodTarget; // target uang disisihkan per periode
  final int periodSaved; // uang yang disisihkan pada periode berjalan
  final String? walletId;
  final List<SavingsDeposit> history;
  final List<CompletedSavingsPlan> completedPlans;
  const SavingsPlan({this.target = 0, this.period = 'Mingguan', this.saved = 0, this.periodTarget = 0, this.periodSaved = 0, this.walletId, this.history = const [], this.completedPlans = const []});
  Map<String, dynamic> toJson() => {'target': target, 'period': period, 'saved': saved, 'periodTarget': periodTarget, 'periodSaved': periodSaved, 'walletId': walletId, 'history': history.map((e) => e.toJson()).toList(), 'completedPlans': completedPlans.map((e) => e.toJson()).toList()};
  factory SavingsPlan.fromJson(Map<String, dynamic> j) => SavingsPlan(
    target: (j['target'] as num?)?.toInt() ?? 0,
    period: j['period'] as String? ?? 'Mingguan',
    saved: (j['saved'] as num?)?.toInt() ?? 0,
    periodTarget: (j['periodTarget'] as num?)?.toInt() ?? ((j['saved'] as num?)?.toInt() ?? 0),
    periodSaved: (j['periodSaved'] as num?)?.toInt() ?? ((j['saved'] as num?)?.toInt() ?? 0),
    walletId: j['walletId'] as String?,
    history: ((j['history'] as List<dynamic>?) ?? const []).map((e) => SavingsDeposit.fromJson((e as Map).cast<String, dynamic>())).toList(),
    completedPlans: ((j['completedPlans'] as List<dynamic>?) ?? const []).map((e) => CompletedSavingsPlan.fromJson((e as Map).cast<String, dynamic>())).toList(),
  );
}

class FinanceController extends ChangeNotifier {
  final SecureStore store;
  final FinanceApiService api;
  FinanceData _data = FinanceData.seeded();
  bool _loaded = false;
  bool _hiddenBalance = false;
  int _tabIndex = 1; // 0 Insight, 1 Beranda, 2 Riwayat
  bool _online = false;
  int _monthlyBudget = 2700000;
  SavingsPlan _savings = const SavingsPlan();
  bool _notifEnabled = true;
  DateTime? _budgetStartDate;

  FinanceController(this.store, {FinanceApiService? api}) : api = api ?? FinanceApiService();

  FinanceData get data => _data;
  bool get loaded => _loaded;
  bool get hiddenBalance => _hiddenBalance;
  int get tabIndex => _tabIndex;
  bool get online => _online;
  int get monthlyBudget => _monthlyBudget;
  SavingsPlan get savings => _savings;
  bool get notifEnabled => _notifEnabled;
  DateTime? get budgetStartDate => _budgetStartDate;

  List<Wallet> get wallets => _data.wallets;
  List<Txn> get txns => [..._data.txns]..sort((a, b) => b.date.compareTo(a.date));
  int get totalBalance => _data.totalBalance;

  /// Periode anggaran bulanan dihitung dari tanggal awal pengguna memakai fitur.
  DateTime budgetPeriodStart([DateTime? now]) {
    final n = now ?? DateTime.now();
    final start = _budgetStartDate;
    if (start == null) return DateTime(n.year, n.month, 1);
    final anchorDay = start.day;
    // Tentukan tanggal anchor di bulan ini (clamp ke akhir bulan).
    int dayThisMonth = anchorDay;
    final lastThis = DateTime(n.year, n.month + 1, 0).day;
    if (dayThisMonth > lastThis) dayThisMonth = lastThis;
    var candidate = DateTime(n.year, n.month, dayThisMonth);
    if (n.isBefore(candidate)) {
      // pakai anchor bulan sebelumnya
      final prev = DateTime(n.year, n.month - 1, 1);
      final lastPrev = DateTime(prev.year, prev.month + 1, 0).day;
      var d = anchorDay; if (d > lastPrev) d = lastPrev;
      candidate = DateTime(prev.year, prev.month, d);
    }
    return candidate;
  }

  DateTime budgetPeriodEnd([DateTime? now]) {
    final s = budgetPeriodStart(now);
    // end = day before next anchor month
    final nextMonth = DateTime(s.year, s.month + 1, 1);
    final lastNext = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
    final start = _budgetStartDate;
    final anchorDay = start?.day ?? s.day;
    var d = anchorDay; if (d > lastNext) d = lastNext;
    final nextAnchor = DateTime(nextMonth.year, nextMonth.month, d);
    return nextAnchor.subtract(const Duration(seconds: 1));
  }

  int spentInCurrentBudgetPeriod([DateTime? now]) {
    final start = budgetPeriodStart(now);
    final end = budgetPeriodEnd(now);
    return _data.txns
        .where((t) => t.kind == 'expense' && !t.date.isBefore(start) && !t.date.isAfter(end))
        .fold<int>(0, (s, t) => s + t.amount);
  }

  String _scope = 'guest';
  String get _key => 'doka_finance_$_scope';
  String get _planKey => 'doka_plan_$_scope';

  String _normScope(String? email) {
    final e = (email ?? '').trim().toLowerCase();
    if (e.isEmpty) return 'guest';
    return e.replaceAll(RegExp(r'[^a-z0-9@._-]'), '_');
  }

  Future<void> bindUser(String? email) async {
    final next = _normScope(email);
    if (next == _scope && _loaded && _data.wallets.isNotEmpty) return;
    if (next == _scope && _loaded && _data.wallets.isEmpty) { _loaded = false; }
    _scope = next;
    api.userEmail = email?.trim().toLowerCase();
    _loaded = false;
    _online = false;
    _monthlyBudget = 0;
    _notifEnabled = true;
    _budgetStartDate = null;
    _savings = SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0);
    _data = FinanceData(wallets: const [], txns: const []);
    await load();
  }

  /// Reset all finance data for the currently bound account (like a fresh account).
  Future<void> resetData() async {
    final remote = await api.resetData();
    if (remote != null) {
      _data = remote;
      _online = true;
    } else {
      // fallback: clear in-memory (DB unreachable)
      _data = FinanceData(wallets: const [], txns: const []);
      _online = false;
    }
    _monthlyBudget = 0;
    _notifEnabled = true;
    _budgetStartDate = null;
    _savings = const SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0);
    _loaded = true;
    notifyListeners();
    await _persistPlan();
  }

  /// Delete persisted finance/plan data for a specific account email.
  Future<void> deleteDataForEmail(String? email) async {
    // Mode lokal: penghapusan akun juga menghapus data finance/plan di database lokal.
    final scope = _normScope(email);
    if (scope == _scope) {
      _loaded = false;
      _monthlyBudget = 0;
      _notifEnabled = true;
      _budgetStartDate = null;
      _savings = const SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0);
      _data = FinanceData(wallets: const [], txns: const []);
      notifyListeners();
    }
  }

  Future<void> load() async {
    if (_loaded) return;
    // api.userEmail is set by bindUser()
    try {
      final remote = await api.bootstrap();
      if (remote != null) {
        _data = remote;
        _online = true;
      } else {
        _online = false;
        _data = FinanceData(wallets: const [], txns: const []);
      }
    } catch (_) {
      _online = false;
      _data = FinanceData(wallets: const [], txns: const []);
    }
    // Fallback aman: pastikan 7 dompet default selalu tersedia (offline/clean install).
    if (_data.wallets.isEmpty) {
      _data = FinanceData(wallets: _defaultWalletsMaster(), txns: _data.txns);
      // coba persist ke DB lokal agar saldo/transaksi bisa tersimpan normal
      for (final w in _data.wallets) {
        try { await api.saveWallet(w); } catch (_) {}
      }
      // coba bootstrap ulang setelah persist
      try {
        final remote2 = await api.bootstrap();
        if (remote2 != null && remote2.wallets.isNotEmpty) {
          _data = remote2;
          _online = true;
        }
      } catch (_) {}
    } else {
      // jika ada tapi kurang dari 7 default, lengkapi yang hilang
      await _ensureDefaultWallets();
    }

    try {
      final plan = await api.fetchPlan();
      if (plan != null) {
        _monthlyBudget = (plan['monthlyBudget'] as num?)?.toInt() ?? 0;
        _notifEnabled = plan['notifEnabled'] as bool? ?? true;
        final bsd = plan['budgetStartDate'] as String?;
        _budgetStartDate = bsd == null || bsd.isEmpty ? null : DateTime.tryParse(bsd);
        // fallback untuk data lama: jika budget sudah ada tapi start date belum ada
        if (_monthlyBudget > 0 && _budgetStartDate == null) {
          _budgetStartDate = DateTime.now();
        }
        _savings = SavingsPlan.fromJson((plan['savings'] as Map<String, dynamic>? ?? const {}));
      } else {
        _monthlyBudget = 0;
        _notifEnabled = true;
        _budgetStartDate = null;
        _savings = const SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0);
      }
    } catch (_) {
      _monthlyBudget = 0;
      _notifEnabled = true;
      _budgetStartDate = null;
      _savings = const SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0);
    }

    _loaded = true;
    notifyListeners();
    // sync notifikasi lokal (pengingat tabungan/anggaran)
    try { await syncNotificationSchedules(); } catch (_) {}
  }

  List<Wallet> _defaultWalletsMaster() {
    const defaults = [
      Wallet(id: 'w_wondr', name: 'wondr by BNI', type: 'bank', balance: 0, colorKey: 'bni'),
      Wallet(id: 'w_bca', name: 'BCA', type: 'bank', balance: 0, colorKey: 'bca'),
      Wallet(id: 'w_shopeepay', name: 'ShopeePay', type: 'ewallet', balance: 0, colorKey: 'shopee'),
      Wallet(id: 'w_gopay', name: 'gopay', type: 'ewallet', balance: 0, colorKey: 'gopay'),
      Wallet(id: 'w_brimo', name: 'BRImo', type: 'bank', balance: 0, colorKey: 'bri'),
      Wallet(id: 'w_dana', name: 'DANA', type: 'ewallet', balance: 0, colorKey: 'dana'),
      Wallet(id: 'w_ovo', name: 'OVO', type: 'ewallet', balance: 0, colorKey: 'ovo'),
    ];
    return List<Wallet>.from(defaults);
  }

  Future<void> _ensureDefaultWallets() async {
    const defaults = [
      Wallet(id: 'w1', name: 'wondr by BNI', type: 'bank', balance: 0, colorKey: 'bni'),
      Wallet(id: 'w2', name: 'BCA', type: 'bank', balance: 0, colorKey: 'bca'),
      Wallet(id: 'w3', name: 'ShopeePay', type: 'ewallet', balance: 0, colorKey: 'shopee'),
      Wallet(id: 'w4', name: 'gopay', type: 'ewallet', balance: 0, colorKey: 'gopay'),
      Wallet(id: 'w5', name: 'BRImo', type: 'bank', balance: 0, colorKey: 'bri'),
      Wallet(id: 'w6', name: 'DANA', type: 'ewallet', balance: 0, colorKey: 'dana'),
      Wallet(id: 'w7', name: 'OVO', type: 'ewallet', balance: 0, colorKey: 'ovo'),
    ];
    bool hasDefault(Wallet d) {
      final dk = d.colorKey.toLowerCase();
      return _data.wallets.any((w) {
        final wk = w.colorKey.toLowerCase();
        final n = w.name.toLowerCase();
        if (wk == dk) return true;
        switch (dk) {
          case 'bni': return n.contains('wondr') || n.contains('bni');
          case 'bca': return n.contains('bca');
          case 'shopee': return n.contains('shopee');
          case 'gopay': return n.contains('gopay') || n.contains('gojek');
          case 'bri': return n.contains('brimo') || n == 'bri' || n.contains('bri ');
          case 'dana': return n.contains('dana');
          case 'ovo': return n.contains('ovo');
        }
        return false;
      });
    }
    final missing = defaults.where((d) => !hasDefault(d)).toList();
    if (missing.isEmpty) return;
    final add = <Wallet>[];
    for (final d in missing) {
      final w = Wallet(id: _id('w'), name: d.name, type: d.type, balance: d.balance, colorKey: d.colorKey);
      final saved = await api.saveWallet(w); // coba simpan ke backend jika aktif
      add.add(saved ?? w);
    }
    _data = FinanceData(wallets: [..._data.wallets, ...add], txns: _data.txns);
    await _persist();
  }

  Future<void> _persist() async {
    // Mode lokal: data disimpan langsung ke SQLite lokal per operasi.
  }

  Future<void> _persistPlan() async {
    // Mode lokal: simpan plan/budget/savings ke SQLite lokal.
    try {
      await api.savePlan(monthlyBudget: _monthlyBudget, notifEnabled: _notifEnabled, savings: _savings.toJson(), budgetStartDate: _budgetStartDate?.toIso8601String());
    } catch (_) {}
  }

  Future<void> setNotifEnabled(bool v) async {
    _notifEnabled = v;
    notifyListeners();
    await _persistPlan();
    await NotificationService.instance.scheduleDailyBudgetReminder(enabled: v);
    await NotificationService.instance.scheduleDailySavingsReminder(
      enabled: v && _savings.target > 0,
      message: 'Jangan lupa menabung hari ini.',
    );
  }

  Future<void> _notifyTransaction(Txn txn, String walletName) async {
    if (!_notifEnabled) return;
    await NotificationService.instance.showTransactionSaved(kind: txn.kind, amount: txn.amount, walletName: walletName);
  }

  Future<void> _checkBudgetWarning() async {
    if (!_notifEnabled) return;
    if (_monthlyBudget <= 0) return;
    final used = spentInCurrentBudgetPeriod();
    final pct = ((used / _monthlyBudget) * 100).floor();
    if (pct >= 80) {
      final remaining = (_monthlyBudget - used).clamp(0, _monthlyBudget).toInt();
      await NotificationService.instance.showBudgetWarning(percent: pct, remaining: remaining);
    }
  }

  Future<void> syncNotificationSchedules() async {
    if (!_notifEnabled) {
      await NotificationService.instance.cancelAllReminders();
      return;
    }
    await NotificationService.instance.scheduleDailyBudgetReminder(enabled: true);
    await NotificationService.instance.scheduleDailySavingsReminder(
      enabled: _savings.target > 0,
      message: 'Jangan lupa menabung hari ini.',
    );
  }

  Future<void> setMonthlyBudget(int value) async {
    _monthlyBudget = value < 0 ? 0 : value;
    // Tanggal awal pengguna menggunakan fitur anggaran (untuk reset bulanan).
    if (_monthlyBudget > 0 && _budgetStartDate == null) {
      _budgetStartDate = DateTime.now();
    }
    if (_monthlyBudget <= 0) {
      _budgetStartDate = null;
    }
    notifyListeners();
    await _persistPlan();
  }

  Future<void> setSavingsPlan({required int target, required String period, required int saved, required int periodTarget, int? periodSaved, String? walletId}) async {
    _savings = SavingsPlan(target: target, period: period, saved: saved, periodTarget: periodTarget, periodSaved: periodSaved ?? saved, walletId: walletId, history: _savings.history, completedPlans: _savings.completedPlans);
    notifyListeners();
    await _persistPlan();
  }

  Future<void> addSavingsDeposit(int amount, {DateTime? date}) async {
    if (amount <= 0) return;
    final entry = SavingsDeposit(amount: amount, date: date ?? DateTime.now());
    _savings = SavingsPlan(
      target: _savings.target,
      period: _savings.period,
      saved: _savings.saved + amount, // tetap bertambah walau target tercapai
      periodTarget: _savings.periodTarget,
      periodSaved: _savings.periodSaved + amount,
      walletId: _savings.walletId,
      history: [..._savings.history, entry],
      completedPlans: _savings.completedPlans,
    );
    notifyListeners();
    await _persistPlan();
  }

  Future<void> removeSavingsDeposit(int amount, {DateTime? date}) async {
    if (amount <= 0) return;
    final list = [..._savings.history];
    // remove one matching entry (same amount, closest date) if possible
    int idx = -1;
    for (int i = list.length - 1; i >= 0; i--) {
      if (list[i].amount == amount) { idx = i; break; }
    }
    if (idx >= 0) list.removeAt(idx);
    final newSaved = (_savings.saved - amount);
    final newPeriodSaved = (_savings.periodSaved - amount);
    _savings = SavingsPlan(
      target: _savings.target,
      period: _savings.period,
      saved: newSaved < 0 ? 0 : newSaved,
      periodTarget: _savings.periodTarget,
      periodSaved: newPeriodSaved < 0 ? 0 : newPeriodSaved,
      walletId: _savings.walletId,
      history: list,
      completedPlans: _savings.completedPlans,
    );
    notifyListeners();
    await _persistPlan();
  }

  Future<void> clearSavingsPlan() async {
    _savings = SavingsPlan(target: 0, period: 'Bulanan', saved: 0, periodTarget: 0, periodSaved: 0, history: const [], completedPlans: _savings.completedPlans);
    notifyListeners();
    await _persistPlan();
  }

  /// Hapus seluruh riwayat tabungan (history deposit + rencana selesai).
  Future<void> clearSavingsHistory() async {
    _savings = SavingsPlan(
      target: _savings.target,
      period: _savings.period,
      saved: _savings.saved,
      periodTarget: _savings.periodTarget,
      periodSaved: _savings.periodSaved,
      walletId: _savings.walletId,
      history: const [],
      completedPlans: const [],
    );
    notifyListeners();
    await _persistPlan();
  }
  /// Arsipkan rencana tabungan yang sudah tercapai lalu reset rencana aktif.
  Future<void> completeSavingsPlan() async {
    if (_savings.target <= 0) return;
    final completed = CompletedSavingsPlan(
      target: _savings.target,
      period: _savings.period,
      saved: _savings.saved,
      completedAt: DateTime.now(),
    );
    _savings = SavingsPlan(
      target: 0,
      period: 'Bulanan',
      saved: 0,
      periodTarget: 0,
      periodSaved: 0,
      history: const [],
      completedPlans: [..._savings.completedPlans, completed],
    );
    notifyListeners();
    await _persistPlan();
  }

  void setTab(int i) {
    _tabIndex = i.clamp(0, 2);
    notifyListeners();
  }

  void toggleBalanceVisibility() {
    _hiddenBalance = !_hiddenBalance;
    notifyListeners();
  }

  String _id(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(9999)}';

  Future<SaveResult> addWallet({required String name, required String type, required int balance, required String colorKey}) async {
    final w = Wallet(id: _id('w'), name: name.trim(), type: type, balance: balance, colorKey: colorKey);
    final saved = await api.saveWallet(w);
    if (saved == null) {
      _online = false;
      return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal menyimpan dompet (cek database lokal).');
    }
    _online = true;
    _data = FinanceData(wallets: [..._data.wallets.where((x) => x.id != saved.id), saved], txns: _data.txns);
    notifyListeners();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Dompet tersimpan ke database.');
  }

  Future<SaveResult> updateWallet({required String id, required String name, required String type, required int balance, required String colorKey}) async {
    final exists = _data.wallets.any((w) => w.id == id);
    if (!exists) return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Dompet tidak ditemukan.');
    final updated = Wallet(id: id, name: name.trim(), type: type, balance: balance, colorKey: colorKey);
    final saved = await api.saveWallet(updated);
    if (saved == null) {
      _online = false;
      return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal memperbarui dompet (cek database lokal).');
    }
    _online = true;
    _data = FinanceData(wallets: _data.wallets.map((w) => w.id == id ? saved : w).toList(), txns: _data.txns);
    notifyListeners();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Dompet diperbarui di database.');
  }

  Future<SaveResult> deleteWallet(String id) async {
    final exists = _data.wallets.any((w) => w.id == id);
    if (!exists) return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Dompet tidak ditemukan.');
    final ok = await api.deleteWallet(id);
    if (!ok) return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal menghapus dompet (cek database lokal).');
    _data = FinanceData(
      wallets: _data.wallets.where((w) => w.id != id).toList(),
      txns: _data.txns.where((t) => t.walletId != id).toList(),
    );
    notifyListeners();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Dompet dihapus.');
  }

  Future<SaveResult> addTxn({
    required String title,
    required int amount,
    required String kind,
    required String category,
    required String walletId,
    required DateTime date,
    String? note,
  }) async {
    final txn = Txn(
      id: _id('t'),
      title: title.trim(),
      amount: amount,
      kind: kind,
      category: category,
      walletId: walletId,
      date: date,
      note: note?.trim().isEmpty == true ? null : note?.trim(),
    );

    final remote = await api.saveTxn(txn);
    if (remote == null) {
      _online = false;
      notifyListeners();
      return SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal menyimpan transaksi: ' + (api.lastError ?? 'cek database lokal.'));
    }
    final savedTxn = remote['txn'] as Txn;
    final savedWallet = remote['wallet'] as Wallet;
    final wallets = _data.wallets.map((w) => w.id == savedWallet.id ? savedWallet : w).toList();
    _data = FinanceData(wallets: wallets, txns: [savedTxn, ..._data.txns.where((t) => t.id != savedTxn.id)]);
    _online = true;
    notifyListeners();
    await _notifyTransaction(savedTxn, savedWallet.name);
    await _checkBudgetWarning();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Transaksi tersimpan ke database.');
  }

  Future<SaveResult> updateTxn({
    required String id,
    required String title,
    required int amount,
    required String kind,
    required String category,
    required String walletId,
    required DateTime date,
    String? note,
  }) async {
    final old = _data.txns.where((t) => t.id == id).toList();
    if (old.isEmpty) return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Transaksi tidak ditemukan.');
    final prev = old.first;
    final updated = Txn(id: id, title: title.trim(), amount: amount, kind: kind, category: category, walletId: walletId, date: date, note: note?.trim().isEmpty == true ? null : note?.trim());

    final remote = await api.updateTxn(updated);
    if (remote == null) {
      _online = false;
      notifyListeners();
      return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal memperbarui transaksi (cek database lokal).');
    }
    final savedTxn = remote['txn'] as Txn;
    _data = FinanceData(wallets: _data.wallets, txns: _data.txns.map((t) => t.id == id ? savedTxn : t).toList());
    _online = true;
    final fresh = await api.bootstrap();
    if (fresh != null) { _data = fresh; }

    // Integrasi tabungan: sesuaikan rencana tabungan saat transaksi tabungan diedit.
    bool isSavingsCat(String c) => c == 'Tabungan' || c == 'Savings';
    final wasSavings = isSavingsCat(prev.category);
    final nowSavings = isSavingsCat(category);
    if (wasSavings) {
      await removeSavingsDeposit(prev.amount, date: prev.date);
    }
    if (nowSavings) {
      await addSavingsDeposit(amount, date: date);
    }
    notifyListeners();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Transaksi diperbarui di database.');
  }

  Future<SaveResult> deleteTxn(String id) async {
    final old = _data.txns.where((t) => t.id == id).toList();
    if (old.isEmpty) return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Transaksi tidak ditemukan.');
    final prev = old.first;

    final remoteOk = await api.deleteTxn(id);
    if (!remoteOk) {
      _online = false;
      notifyListeners();
      return const SaveResult(ok: false, sync: SyncStatus.failed, message: 'Gagal menghapus transaksi (cek database lokal).');
    }
    final fresh = await api.bootstrap();
    if (fresh != null) {
      _data = fresh;
    } else {
      _data = FinanceData(wallets: _data.wallets, txns: _data.txns.where((t) => t.id != id).toList());
    }
    // Integrasi tabungan: jika transaksi tabungan dihapus, kurangi rencana tabungan.
    final isSavings = prev.category == 'Tabungan' || prev.category == 'Savings';
    if (isSavings) {
      await removeSavingsDeposit(prev.amount, date: prev.date);
    }
    _online = true;
    notifyListeners();
    return const SaveResult(ok: true, sync: SyncStatus.synced, message: 'Transaksi dihapus dari database.');
  }

  Wallet? walletById(String id) {
    for (final w in _data.wallets) {
      if (w.id == id) return w;
    }
    return null;
  }
}





