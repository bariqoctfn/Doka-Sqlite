import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
    }
    final path = kIsWeb ? 'doka.db' : p.join(await getDatabasesPath(), 'doka.db');
    final opened = await openDatabase(
      path,
      version: 1,
      onConfigure: (d) async {
        await d.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (d, v) async {
        await _createTables(d);
      },
      onOpen: (d) async {
        await _createTables(d); // safe for upgrades/missing tables
      },
    );
    _db = opened;
    return opened;
  }

  Future<void> _createTables(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        full_name TEXT NOT NULL,
        username TEXT NOT NULL UNIQUE,
        email TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        salt TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS wallets (
        id TEXT PRIMARY KEY,
        user_id INTEGER NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        balance INTEGER NOT NULL DEFAULT 0,
        color_key TEXT NOT NULL DEFAULT 'purple',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        user_id INTEGER NULL,
        wallet_id TEXT NOT NULL,
        title TEXT NOT NULL,
        amount INTEGER NOT NULL,
        kind TEXT NOT NULL,
        category TEXT NOT NULL,
        note TEXT NULL,
        date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
      )
    ''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS user_plans (
        user_id INTEGER PRIMARY KEY,
        monthly_budget INTEGER NOT NULL DEFAULT 0,
        notif_enabled INTEGER NOT NULL DEFAULT 1,
        savings_target INTEGER NOT NULL DEFAULT 0,
        savings_period TEXT NOT NULL DEFAULT 'Bulanan',
        savings_saved INTEGER NOT NULL DEFAULT 0,
        period_target INTEGER NOT NULL DEFAULT 0,
        period_saved INTEGER NOT NULL DEFAULT 0,
        savings_wallet_id TEXT NULL,
        completed_plans_json TEXT NULL,
        budget_start_date TEXT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');
    await d.execute('''
      CREATE TABLE IF NOT EXISTS savings_deposits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        amount INTEGER NOT NULL,
        date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');
    await d.execute('CREATE INDEX IF NOT EXISTS idx_wallets_user ON wallets(user_id)');
    await d.execute('CREATE INDEX IF NOT EXISTS idx_txn_user ON transactions(user_id)');
    await d.execute('CREATE INDEX IF NOT EXISTS idx_txn_wallet ON transactions(wallet_id)');
    await d.execute('CREATE INDEX IF NOT EXISTS idx_dep_user ON savings_deposits(user_id)');
    await _seedDefaultUser(d);
  }

  Future<void> _seedDefaultUser(Database d) async {
    // Akun lokal default untuk percobaan/offline (bisa login langsung setelah instal).
    const username = 'bar';
    const email = 'bar@doka.local';
    const fullName = 'Bar';
    const password = '123';
    final existing = await d.query('users', columns: ['id'], where: 'LOWER(username) = ? OR LOWER(email) = ?', whereArgs: [username, email], limit: 1);
    if (existing.isNotEmpty) return;
    final salt = Random().nextInt(0x7fffffff).toRadixString(16);
    final hash = _hashPassword(password, salt);
    final now = _now();
    await d.insert('users', {
      'full_name': fullName,
      'username': username,
      'email': email,
      'password_hash': hash,
      'salt': salt,
      'created_at': now,
    });
  }

  String _now() => DateTime.now().toIso8601String();
  String _id(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(99999)}';
  String _normEmail(String email) => email.trim().toLowerCase();
  String _hashPassword(String password, String salt) {
    final bytes = utf8.encode('$salt:$password');
    return sha256.convert(bytes).toString();
  }

  Future<Map<String, Object?>?> _getUserByEmail(String email) async {
    final e = _normEmail(email);
    if (e.isEmpty) return null;
    final d = await db;
    final rows = await d.query('users', columns: ['id', 'full_name', 'username', 'email'], where: 'email = ?', whereArgs: [e], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int?> _userIdByEmail(String email) async {
    final u = await _getUserByEmail(email);
    final v = u?['id'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return null;
  }

  /// For offline mode: ensure a local user row exists for the given email so
  /// finance data can be stored even when the account was created on an old backend.
  Future<int> _ensureUserIdByEmail(String email) async {
    final e = _normEmail(email);
    final existing = await _userIdByEmail(e);
    if (existing != null) return existing;
    final d = await db;
    final now = _now();
    final uname = e.contains('@') ? e.split('@').first : e;
    final id = await d.insert('users', {
      'full_name': uname,
      'username': uname,
      'email': e,
      'password_hash': '',
      'salt': '',
      'created_at': now,
    });
    return id;
  }

  // ---------- Auth ----------
  Future<Map<String, dynamic>> register({required String fullName, required String username, required String email, required String password}) async {
    final d = await db;
    final e = _normEmail(email);
    final u = username.trim();
    final fn = fullName.trim();
    if (fn.isEmpty || u.isEmpty || e.isEmpty || password.isEmpty) {
      throw Exception('Semua field wajib diisi.');
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e)) {
      throw Exception('Format email tidak valid.');
    }
    if (password.length < 6) {
      throw Exception('Password minimal 6 karakter.');
    }
    final exists = await d.query('users', columns: ['id'], where: 'email = ? OR username = ?', whereArgs: [e, u], limit: 1);
    if (exists.isNotEmpty) {
      throw Exception('Email/Username sudah terdaftar');
    }
    final salt = Random().nextInt(0x7fffffff).toRadixString(16);
    final hash = _hashPassword(password, salt);
    await d.insert('users', {
      'full_name': fn,
      'username': u,
      'email': e,
      'password_hash': hash,
      'salt': salt,
      'created_at': _now(),
    });
    return {'fullName': fn, 'username': u, 'email': e};
  }

  Future<Map<String, dynamic>> login({required String identifier, required String password}) async {
    final d = await db;
    final idf = identifier.trim().toLowerCase();
    if (idf.isEmpty || password.isEmpty) throw Exception('User/Email dan password wajib diisi.');
    final rows = await d.rawQuery('SELECT full_name, username, email, password_hash, salt FROM users WHERE LOWER(email)=? OR LOWER(username)=? LIMIT 1', [idf, idf]);
    if (rows.isEmpty) throw Exception('User/Email atau password salah');
    final u = rows.first;
    final salt = (u['salt'] as String?) ?? '';
    final hash = (u['password_hash'] as String?) ?? '';
    if (hash != _hashPassword(password, salt)) throw Exception('User/Email atau password salah');
    return {
      'fullName': (u['full_name'] as String?) ?? '',
      'username': (u['username'] as String?) ?? '',
      'email': (u['email'] as String?) ?? '',
    };
  }

  Future<void> changePassword({required String email, required String oldPassword, required String newPassword}) async {
    final d = await db;
    final e = _normEmail(email);
    if (e.isEmpty) throw Exception('Email wajib diisi.');
    if (newPassword.length < 6) throw Exception('Password baru minimal 6 karakter.');
    final rows = await d.query('users', where: 'email = ?', whereArgs: [e], limit: 1);
    if (rows.isEmpty) throw Exception('Akun tidak ditemukan.');
    final u = rows.first;
    final salt = (u['salt'] as String?) ?? '';
    final hash = (u['password_hash'] as String?) ?? '';
    if (hash != _hashPassword(oldPassword, salt)) throw Exception('Password saat ini salah.');
    final newSalt = Random().nextInt(0x7fffffff).toRadixString(16);
    await d.update('users', {'password_hash': _hashPassword(newPassword, newSalt), 'salt': newSalt}, where: 'id = ?', whereArgs: [u['id']]);
  }

  Future<void> resetPassword({required String email, required String newPassword}) async {
    final d = await db;
    final e = _normEmail(email);
    if (e.isEmpty) throw Exception('Email wajib diisi.');
    if (newPassword.length < 6) throw Exception('Password baru minimal 6 karakter.');
    final rows = await d.query('users', columns: ['id'], where: 'email = ?', whereArgs: [e], limit: 1);
    if (rows.isEmpty) throw Exception('Akun tidak ditemukan.');
    final newSalt = Random().nextInt(0x7fffffff).toRadixString(16);
    await d.update('users', {'password_hash': _hashPassword(newPassword, newSalt), 'salt': newSalt}, where: 'email = ?', whereArgs: [e]);
  }

  Future<void> deleteAccount(String email) async {
    final d = await db;
    final e = _normEmail(email);
    final uid = await _userIdByEmail(e);
    await d.transaction((tx) async {
      if (uid != null) {
        await tx.delete('transactions', where: 'user_id = ?', whereArgs: [uid]);
        await tx.delete('wallets', where: 'user_id = ?', whereArgs: [uid]);
        await tx.delete('savings_deposits', where: 'user_id = ?', whereArgs: [uid]);
        await tx.delete('user_plans', where: 'user_id = ?', whereArgs: [uid]);
        await tx.delete('users', where: 'id = ?', whereArgs: [uid]);
      } else {
        await tx.delete('users', where: 'email = ?', whereArgs: [e]);
      }
    });
  }
  // ---------- Wallets / Finance ----------
  static const _defaultWallets = [
    ['wondr by BNI', 'bank', 'bni'],
    ['BCA', 'bank', 'bca'],
    ['ShopeePay', 'ewallet', 'shopee'],
    ['gopay', 'ewallet', 'gopay'],
    ['BRImo', 'bank', 'bri'],
    ['DANA', 'ewallet', 'dana'],
    ['OVO', 'ewallet', 'ovo'],
  ];

  bool _hasDefault(List<Map<String, Object?>> rows, List<String> d) {
    final dk = d[2].toLowerCase();
    return rows.any((r) {
      final rk = ((r['color_key'] as String?) ?? '').toLowerCase();
      final rn = ((r['name'] as String?) ?? '').toLowerCase();
      if (rk == dk) return true;
      switch (dk) {
        case 'bni': return rn.contains('wondr') || rn.contains('bni');
        case 'bca': return rn.contains('bca');
        case 'shopee': return rn.contains('shopee');
        case 'gopay': return rn.contains('gopay') || rn.contains('gojek');
        case 'bri': return rn.contains('brimo') || rn == 'bri' || rn.contains('bri ');
        case 'dana': return rn.contains('dana');
        case 'ovo': return rn.contains('ovo');
      }
      return false;
    });
  }

  Future<void> ensureDefaultWalletsForUser(int userId) async {
    final d = await db;
    final existing = await d.query('wallets', columns: ['id', 'name', 'color_key'], where: 'user_id = ?', whereArgs: [userId]);
    final now = _now();
    for (final def in _defaultWallets) {
      if (_hasDefault(existing, def)) continue;
      await d.insert('wallets', {
        'id': _id('w'),
        'user_id': userId,
        'name': def[0],
        'type': def[1],
        'balance': 0,
        'color_key': def[2],
        'created_at': now,
        'updated_at': now,
      });
    }
  }

  Future<Map<String, dynamic>> bootstrap(String email) async {
    final uid = await _ensureUserIdByEmail(email);
    await ensureDefaultWalletsForUser(uid);
    final d = await db;
    final wallets = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE user_id=? ORDER BY created_at ASC, rowid ASC', [uid]);
    // Dedupe: hindari dompet default ganda (kasus data lama/migrasi).
    final seen = <String, String>{}; // key -> kept wallet id
    final deduped = <Map<String, Object?>>[];
    for (final w in wallets) {
      final id = (w['id'] ?? '').toString();
      final ck = ((w['colorKey'] as String?) ?? '').toLowerCase().trim();
      final name = ((w['name'] as String?) ?? '').toLowerCase().trim();
      final type = ((w['type'] as String?) ?? '').toLowerCase().trim();
      final key = 'name:$name|ck:$ck|t:$type';
      if (id.isEmpty) continue;
      final keptId = seen[key];
      if (keptId != null) {
        // duplicate -> pindahkan transaksi ke wallet yang dipertahankan lalu hapus duplikat
        try {
          await d.update('transactions', {'wallet_id': keptId}, where: 'wallet_id = ? AND user_id = ?', whereArgs: [id, uid]);
        } catch (_) {}
        try {
          await d.delete('wallets', where: 'id = ? AND user_id = ?', whereArgs: [id, uid]);
        } catch (_) {}
        continue;
      }
      seen[key] = id;
      deduped.add(w);
    }
    var finalWallets = deduped;
    if (finalWallets.isEmpty) {
      // safety net: re-seed defaults then re-read
      await ensureDefaultWalletsForUser(uid);
      final reread = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE user_id=? ORDER BY created_at ASC, rowid ASC', [uid]);
      finalWallets = reread;
    }
    final txns = await d.rawQuery('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE user_id=? ORDER BY date DESC, created_at DESC LIMIT 200', [uid]);
    return {
      'wallets': finalWallets.map((e) => Map<String, dynamic>.from(e)).toList(),
      'txns': txns.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<Map<String, dynamic>> resetData(String email) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    await d.transaction((tx) async {
      await tx.delete('transactions', where: 'user_id = ?', whereArgs: [uid]);
      await tx.delete('wallets', where: 'user_id = ?', whereArgs: [uid]);
      await tx.delete('savings_deposits', where: 'user_id = ?', whereArgs: [uid]);
      await tx.delete('user_plans', where: 'user_id = ?', whereArgs: [uid]);
    });
    return bootstrap(email);
  }

  Future<Map<String, dynamic>?> fetchPlan(String email) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    final rows = await d.query('user_plans', where: 'user_id = ?', whereArgs: [uid], limit: 1);
    final p = rows.isEmpty ? <String, Object?>{} : rows.first;
    final deps = await d.query('savings_deposits', columns: ['amount', 'date'], where: 'user_id = ?', whereArgs: [uid], orderBy: 'date ASC, id ASC');
    List<dynamic> completedPlans = [];
    try {
      final raw = (p['completed_plans_json'] as String?) ?? '[]';
      final decoded = jsonDecode(raw);
      if (decoded is List) completedPlans = decoded;
    } catch (_) {
      completedPlans = [];
    }
    return {
      'monthlyBudget': (p['monthly_budget'] as num?)?.toInt() ?? 0,
      'notifEnabled': p['notif_enabled'] == null ? true : ((p['notif_enabled'] as num).toInt() == 1),
      'budgetStartDate': p['budget_start_date'],
      'savings': {
        'target': (p['savings_target'] as num?)?.toInt() ?? 0,
        'period': (p['savings_period'] as String?) ?? 'Bulanan',
        'saved': (p['savings_saved'] as num?)?.toInt() ?? 0,
        'periodTarget': (p['period_target'] as num?)?.toInt() ?? 0,
        'periodSaved': (p['period_saved'] as num?)?.toInt() ?? 0,
        'walletId': p['savings_wallet_id'],
        'history': deps.map((e) => {'amount': (e['amount'] as num?)?.toInt() ?? 0, 'date': e['date']}).toList(),
        'completedPlans': completedPlans,
      }
    };
  }

  Future<void> savePlan({required String email, required int monthlyBudget, required bool notifEnabled, required Map<String, dynamic> savings, String? budgetStartDate}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    final target = (savings['target'] as num?)?.toInt() ?? 0;
    final period = (savings['period'] as String?) ?? 'Bulanan';
    final saved = (savings['saved'] as num?)?.toInt() ?? 0;
    final periodTarget = (savings['periodTarget'] as num?)?.toInt() ?? 0;
    final periodSaved = (savings['periodSaved'] as num?)?.toInt() ?? 0;
    final walletId = savings['walletId'] as String?;
    final completedPlansJson = jsonEncode((savings['completedPlans'] as List?) ?? const []);
    final history = (savings['history'] as List?) ?? const [];
    final now = _now();

    await d.transaction((tx) async {
      await tx.insert('user_plans', {
        'user_id': uid,
        'monthly_budget': monthlyBudget < 0 ? 0 : monthlyBudget,
        'notif_enabled': notifEnabled ? 1 : 0,
        'savings_target': target < 0 ? 0 : target,
        'savings_period': period,
        'savings_saved': saved < 0 ? 0 : saved,
        'period_target': periodTarget < 0 ? 0 : periodTarget,
        'period_saved': periodSaved < 0 ? 0 : periodSaved,
        'savings_wallet_id': walletId,
        'completed_plans_json': completedPlansJson,
        'budget_start_date': budgetStartDate,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      await tx.delete('savings_deposits', where: 'user_id = ?', whereArgs: [uid]);
      for (final h in history) {
        if (h is! Map) continue;
        final amt = (h['amount'] as num?)?.toInt() ?? 0;
        if (amt <= 0) continue;
        final dt = (h['date'] as String?) ?? now;
        await tx.insert('savings_deposits', {'user_id': uid, 'amount': amt, 'date': dt, 'created_at': now});
      }
    });
  }
  Future<Map<String, dynamic>> saveWallet({required String email, required Map<String, dynamic> body}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    final name = ((body['name'] as String?) ?? '').trim();
    final type = ((body['type'] as String?) ?? 'other').trim();
    final balance = (body['balance'] as num?)?.toInt() ?? 0;
    final colorKey = ((body['colorKey'] as String?) ?? 'purple').trim();
    if (name.isEmpty) throw Exception('Nama dompet wajib diisi.');
    final walletId = ((body['id'] as String?) ?? _id('w'));
    final now = _now();

    final own = await d.query('wallets', columns: ['id'], where: 'id = ? AND (user_id = ? OR user_id IS NULL)', whereArgs: [walletId, uid], limit: 1);
    String finalId = walletId;
    if (own.isNotEmpty) {
      await d.update('wallets', {
        'user_id': uid,
        'name': name,
        'type': type,
        'balance': balance < 0 ? 0 : balance,
        'color_key': colorKey,
        'updated_at': now,
      }, where: 'id = ?', whereArgs: [walletId]);
    } else {
      final exists = await d.query('wallets', columns: ['id'], where: 'id = ?', whereArgs: [walletId], limit: 1);
      finalId = exists.isNotEmpty ? _id('w') : walletId;
      await d.insert('wallets', {
        'id': finalId,
        'user_id': uid,
        'name': name,
        'type': type,
        'balance': balance < 0 ? 0 : balance,
        'color_key': colorKey,
        'created_at': now,
        'updated_at': now,
      });
    }
    final rows = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', [finalId, uid]);
    return Map<String, dynamic>.from(rows.first);
  }

  Future<bool> deleteWallet({required String email, required String walletId}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    await d.transaction((tx) async {
      await tx.delete('transactions', where: 'wallet_id = ? AND user_id = ?', whereArgs: [walletId, uid]);
      await tx.delete('wallets', where: 'id = ? AND user_id = ?', whereArgs: [walletId, uid]);
    });
    return true;
  }

  Future<Map<String, dynamic>> saveTxn({required String email, required Map<String, dynamic> body}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    final title = ((body['title'] as String?) ?? '').trim();
    final amount = ((body['amount'] as num?)?.toInt() ?? 0);
    final kind = (body['kind'] == 'income') ? 'income' : 'expense';
    final category = ((body['category'] as String?) ?? 'Lainnya').trim();
    final walletId = ((body['walletId'] as String?) ?? '').trim();
    final date = (body['date'] as String?) ?? _now();
    final note = body['note'] as String?;
    if (title.isEmpty) throw Exception('Judul transaksi wajib diisi.');
    if (amount <= 0) throw Exception('Nominal harus lebih dari 0.');
    var w = await d.query('wallets', columns: ['id'], where: 'id = ? AND user_id = ?', whereArgs: [walletId, uid], limit: 1);
    if (w.isEmpty) {
      await ensureDefaultWalletsForUser(uid);
      w = await d.query('wallets', columns: ['id'], where: 'id = ? AND user_id = ?', whereArgs: [walletId, uid], limit: 1);
    }
    if (w.isEmpty) {
      // Fallback: if the wallet id came from stale in-memory state, map to any existing wallet.
      final any = await d.query('wallets', columns: ['id'], where: 'user_id = ?', whereArgs: [uid], limit: 1);
      if (any.isNotEmpty) {
        // use existing wallet
        final fallbackId = any.first['id'] as String;
        return await saveTxn(email: email, body: {...body, 'walletId': fallbackId});
      }
      throw Exception('Dompet tidak ditemukan.');
    }
    final txnId = ((body['id'] as String?) ?? _id('t'));
    final now = _now();
    await d.transaction((tx) async {
      await tx.insert('transactions', {
        'id': txnId,
        'user_id': uid,
        'wallet_id': walletId,
        'title': title,
        'amount': amount,
        'kind': kind,
        'category': category,
        'note': note,
        'date': date,
        'created_at': now,
      });
      final delta = kind == 'income' ? amount : -amount;
      await tx.rawUpdate('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', [delta, now, walletId, uid]);
    });
    final txnRows = await d.rawQuery('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE id=? AND user_id=? LIMIT 1', [txnId, uid]);
    final walletRows = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', [walletId, uid]);
    return {'txn': Map<String, dynamic>.from(txnRows.first), 'wallet': Map<String, dynamic>.from(walletRows.first)};
  }

  Future<Map<String, dynamic>> updateTxn({required String email, required Map<String, dynamic> body}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    final txnId = ((body['id'] as String?) ?? '').trim();
    final title = ((body['title'] as String?) ?? '').trim();
    final amount = ((body['amount'] as num?)?.toInt() ?? 0);
    final kind = (body['kind'] == 'income') ? 'income' : 'expense';
    final category = ((body['category'] as String?) ?? 'Lainnya').trim();
    final walletId = ((body['walletId'] as String?) ?? '').trim();
    final date = (body['date'] as String?) ?? _now();
    final note = body['note'] as String?;
    if (txnId.isEmpty) throw Exception('ID transaksi wajib.');
    if (title.isEmpty) throw Exception('Judul transaksi wajib diisi.');
    if (amount <= 0) throw Exception('Nominal harus lebih dari 0.');
    final now = _now();
    await d.transaction((tx) async {
      final oldRows = await tx.rawQuery('SELECT id,wallet_id,amount,kind FROM transactions WHERE id=? AND user_id=? LIMIT 1', [txnId, uid]);
      if (oldRows.isEmpty) throw Exception('Transaksi tidak ditemukan.');
      final prev = oldRows.first;
      final prevAmount = (prev['amount'] as num?)?.toInt() ?? 0;
      final prevKind = (prev['kind'] as String?) ?? 'expense';
      final prevWalletId = (prev['wallet_id'] as String?) ?? '';
      final rollback = prevKind == 'income' ? -prevAmount : prevAmount;
      await tx.rawUpdate('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', [rollback, now, prevWalletId, uid]);

      final w = await tx.query('wallets', columns: ['id'], where: 'id = ? AND user_id = ?', whereArgs: [walletId, uid], limit: 1);
      if (w.isEmpty) throw Exception('Dompet tidak ditemukan.');
      await tx.update('transactions', {
        'wallet_id': walletId,
        'title': title,
        'amount': amount,
        'kind': kind,
        'category': category,
        'note': note,
        'date': date,
      }, where: 'id = ? AND user_id = ?', whereArgs: [txnId, uid]);
      final delta = kind == 'income' ? amount : -amount;
      await tx.rawUpdate('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', [delta, now, walletId, uid]);
    });
    final txnRows = await d.rawQuery('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE id=? AND user_id=? LIMIT 1', [txnId, uid]);
    final walletRows = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', [walletId, uid]);
    return {'txn': Map<String, dynamic>.from(txnRows.first), 'wallet': Map<String, dynamic>.from(walletRows.first)};
  }

  Future<Map<String, dynamic>> deleteTxn({required String email, required String txnId}) async {
    final uid = await _ensureUserIdByEmail(email);
    final d = await db;
    String? walletId;
    final now = _now();
    await d.transaction((tx) async {
      final oldRows = await tx.rawQuery('SELECT id,wallet_id,amount,kind FROM transactions WHERE id=? AND user_id=? LIMIT 1', [txnId, uid]);
      if (oldRows.isEmpty) throw Exception('Transaksi tidak ditemukan.');
      final prev = oldRows.first;
      walletId = (prev['wallet_id'] as String?) ?? '';
      final prevAmount = (prev['amount'] as num?)?.toInt() ?? 0;
      final prevKind = (prev['kind'] as String?) ?? 'expense';
      final rollback = prevKind == 'income' ? -prevAmount : prevAmount;
      await tx.rawUpdate('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', [rollback, now, walletId, uid]);
      await tx.delete('transactions', where: 'id = ? AND user_id = ?', whereArgs: [txnId, uid]);
    });
    final walletRows = await d.rawQuery('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', [walletId, uid]);
    return {'id': txnId, 'wallet': walletRows.isEmpty ? null : Map<String, dynamic>.from(walletRows.first)};
  }
}