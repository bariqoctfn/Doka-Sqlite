/**
 * DOKA backend (SQLite)
 * Run:
 *   npm install   (no external deps required)
 *   node server.js
 *
 * Env (optional):
 *   PORT=3000
 *   DB_PATH=./data/doka.db
 */
const http = require('http');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { URL } = require('url');
const { DatabaseSync } = require('node:sqlite');

const PORT = process.env.PORT || 3000;
const DB_PATH = path.resolve(__dirname, process.env.DB_PATH || './data/doka.db');

let db;
let csrfToken = crypto.randomBytes(16).toString('hex');
const otps = new Map(); // emailLower -> { code, expiresAt }

function json(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, X-CSRF-TOKEN',
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => { data += chunk; if (data.length > 2_000_000) reject(new Error('Body too large')); });
    req.on('end', () => { try { resolve(data ? JSON.parse(data) : {}); } catch (e) { reject(e); } });
    req.on('error', reject);
  });
}

function hashPassword(password, salt) { return crypto.createHash('sha256').update(`${salt}:${password}`).digest('hex'); }
function normalizeEmail(email) { return String(email || '').trim().toLowerCase(); }
function id(prefix) { return prefix + Date.now().toString(36) + Math.random().toString(36).slice(2, 8); }
function asInt(v, def = 0) { const n = Number(String(v ?? '').replace(/[^0-9-]/g, '')); return Number.isFinite(n) ? Math.trunc(n) : def; }
function toIso(v) {
  if (v == null || v === '') return null;
  const d = new Date(v);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}
function toIsoOrNow(v) { return toIso(v) || new Date().toISOString(); }

function rows(sql, ...params) { return db.prepare(sql).all(...params); }
function row(sql, ...params) { return db.prepare(sql).get(...params); }
function run(sql, ...params) { return db.prepare(sql).run(...params); }

function getUserByEmail(email) {
  const e = normalizeEmail(email);
  if (!e) return null;
  return row('SELECT id, full_name, username, email FROM users WHERE email=? LIMIT 1', e) || null;
}

const DEFAULT_WALLETS = [
  ['wondr by BNI', 'bank', 'bni'],
  ['BCA', 'bank', 'bca'],
  ['ShopeePay', 'ewallet', 'shopee'],
  ['gopay', 'ewallet', 'gopay'],
  ['BRImo', 'bank', 'bri'],
  ['DANA', 'ewallet', 'dana'],
  ['OVO', 'ewallet', 'ovo'],
];

function ensureDefaultWalletsForUser(userId) {
  const existing = rows('SELECT id, name, color_key FROM wallets WHERE user_id=?', userId);
  const has = (d) => existing.some((r) => {
    const rk = String(r.color_key || '').toLowerCase();
    const rn = String(r.name || '').toLowerCase();
    const dk = String(d[2]).toLowerCase();
    if (rk === dk) return true;
    if (dk === 'bni') return rn.includes('wondr') || rn.includes('bni');
    if (dk === 'bca') return rn.includes('bca');
    if (dk === 'shopee') return rn.includes('shopee');
    if (dk === 'gopay') return rn.includes('gopay') || rn.includes('gojek');
    if (dk === 'bri') return rn.includes('brimo') || rn === 'bri' || rn.includes('bri ');
    if (dk === 'dana') return rn.includes('dana');
    if (dk === 'ovo') return rn.includes('ovo');
    return false;
  });
  const now = new Date().toISOString();
  for (const d of DEFAULT_WALLETS) {
    if (has(d)) continue;
    const wid = 'w' + Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
    run('INSERT INTO wallets (id,user_id,name,type,balance,color_key,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?)', wid, userId, d[0], d[1], 0, d[2], now, now);
  }
}

function initDb() {
  fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });
  db = new DatabaseSync(DB_PATH);
  db.exec('PRAGMA journal_mode = WAL;');
  db.exec('PRAGMA foreign_keys = ON;');
  db.exec('PRAGMA busy_timeout = 5000;');

  db.exec(`CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    full_name TEXT NOT NULL,
    username TEXT NOT NULL UNIQUE,
    email TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    salt TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )`);

  db.exec(`CREATE TABLE IF NOT EXISTS wallets (
    id TEXT PRIMARY KEY,
    user_id INTEGER NULL,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    balance INTEGER NOT NULL DEFAULT 0,
    color_key TEXT NOT NULL DEFAULT 'purple',
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
  )`);

  db.exec(`CREATE TABLE IF NOT EXISTS transactions (
    id TEXT PRIMARY KEY,
    user_id INTEGER NULL,
    wallet_id TEXT NOT NULL,
    title TEXT NOT NULL,
    amount INTEGER NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('income','expense')),
    category TEXT NOT NULL,
    note TEXT NULL,
    date TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE
  )`);

  db.exec(`CREATE TABLE IF NOT EXISTS user_plans (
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
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
  )`);

  db.exec(`CREATE TABLE IF NOT EXISTS savings_deposits (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL,
    amount INTEGER NOT NULL,
    date TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
  )`);

  // Safe migration for existing DBs (add columns/indexes if missing).
  for (const sql of [
    "ALTER TABLE wallets ADD COLUMN user_id INTEGER NULL",
    "ALTER TABLE transactions ADD COLUMN user_id INTEGER NULL",
    "ALTER TABLE user_plans ADD COLUMN completed_plans_json TEXT NULL",
    "ALTER TABLE user_plans ADD COLUMN budget_start_date TEXT NULL",
  ]) { try { db.exec(sql); } catch (_) {} }

  db.exec('CREATE INDEX IF NOT EXISTS idx_wallets_user ON wallets(user_id)');
  db.exec('CREATE INDEX IF NOT EXISTS idx_txn_user ON transactions(user_id)');
  db.exec('CREATE INDEX IF NOT EXISTS idx_txn_wallet ON transactions(wallet_id)');
  db.exec('CREATE INDEX IF NOT EXISTS idx_dep_user ON savings_deposits(user_id)');
}

function getBootstrap(userId) {
  ensureDefaultWalletsForUser(userId);
  const wallets = rows('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE user_id=? ORDER BY created_at ASC, rowid ASC', userId);
  const txns = rows('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE user_id=? ORDER BY date DESC, created_at DESC LIMIT 200', userId)
    .map((t) => ({ ...t, date: toIsoOrNow(t.date) }));
  return { wallets, txns };
}
const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET,POST,OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type, X-CSRF-TOKEN' });
      return res.end();
    }
    if (req.method === 'GET' && url.pathname === '/api/health') return json(res, 200, { ok: true, service: 'doka-backend', db: 'sqlite' });
    if (req.method === 'GET' && (url.pathname === '/api/bootstrap' || url.pathname === '/bootstrap')) {
      const email = String(url.searchParams.get('email') || '').trim();
      const user = getUserByEmail(email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const data = getBootstrap(user.id);
      return json(res, 200, { ok: true, csrf: csrfToken, data });
    }

    if (req.method === 'POST' && url.pathname === '/api/reset-data') {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      db.exec('BEGIN');
      try {
        run('DELETE FROM transactions WHERE user_id=?', user.id);
        run('DELETE FROM wallets WHERE user_id=?', user.id);
        run('DELETE FROM savings_deposits WHERE user_id=?', user.id);
        run('DELETE FROM user_plans WHERE user_id=?', user.id);
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      const data = getBootstrap(user.id);
      return json(res, 200, { ok: true, data });
    }

    if (req.method === 'GET' && url.pathname === '/api/plan') {
      const email = String(url.searchParams.get('email') || '').trim();
      const user = getUserByEmail(email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const p = row('SELECT monthly_budget, notif_enabled, savings_target, savings_period, savings_saved, period_target, period_saved, savings_wallet_id, completed_plans_json, budget_start_date FROM user_plans WHERE user_id=? LIMIT 1', user.id) || {};
      const deps = rows('SELECT amount, date FROM savings_deposits WHERE user_id=? ORDER BY date ASC, id ASC', user.id);
      let completedPlans = [];
      try { completedPlans = JSON.parse(p.completed_plans_json || '[]'); if (!Array.isArray(completedPlans)) completedPlans = []; } catch (_) { completedPlans = []; }
      return json(res, 200, { ok: true, plan: {
        monthlyBudget: Number(p.monthly_budget || 0),
        notifEnabled: p.notif_enabled == null ? true : !!Number(p.notif_enabled),
        budgetStartDate: toIso(p.budget_start_date),
        savings: {
          target: Number(p.savings_target || 0),
          period: p.savings_period || 'Bulanan',
          saved: Number(p.savings_saved || 0),
          periodTarget: Number(p.period_target || 0),
          periodSaved: Number(p.period_saved || 0),
          walletId: p.savings_wallet_id || null,
          history: deps.map(d => ({ amount: Number(d.amount || 0), date: toIsoOrNow(d.date) })),
          completedPlans,
        }
      }});
    }

    if (req.method === 'POST' && url.pathname === '/api/plan/simpan') {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const monthlyBudget = Math.max(0, asInt(body.monthlyBudget, 0));
      const notifEnabled = body.notifEnabled === false ? 0 : 1;
      const budgetStartDate = toIso(body.budgetStartDate);
      const s = body.savings || {};
      const target = Math.max(0, asInt(s.target, 0));
      const period = String(s.period || 'Bulanan');
      const saved = Math.max(0, asInt(s.saved, 0));
      const periodTarget = Math.max(0, asInt(s.periodTarget, 0));
      const periodSaved = Math.max(0, asInt(s.periodSaved, 0));
      const walletId = s.walletId ? String(s.walletId) : null;
      const completedPlansJson = JSON.stringify(Array.isArray(s.completedPlans) ? s.completedPlans : []);
      const now = new Date().toISOString();
      const history = Array.isArray(s.history) ? s.history : [];

      db.exec('BEGIN');
      try {
        run(
          `INSERT INTO user_plans (user_id, monthly_budget, notif_enabled, savings_target, savings_period, savings_saved, period_target, period_saved, savings_wallet_id, completed_plans_json, budget_start_date, updated_at)
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
           ON CONFLICT(user_id) DO UPDATE SET
             monthly_budget=excluded.monthly_budget,
             notif_enabled=excluded.notif_enabled,
             savings_target=excluded.savings_target,
             savings_period=excluded.savings_period,
             savings_saved=excluded.savings_saved,
             period_target=excluded.period_target,
             period_saved=excluded.period_saved,
             savings_wallet_id=excluded.savings_wallet_id,
             completed_plans_json=excluded.completed_plans_json,
             budget_start_date=excluded.budget_start_date,
             updated_at=excluded.updated_at`,
          user.id, monthlyBudget, notifEnabled, target, period, saved, periodTarget, periodSaved, walletId, completedPlansJson, budgetStartDate, now
        );
        run('DELETE FROM savings_deposits WHERE user_id=?', user.id);
        for (const h of history) {
          const amt = Math.max(0, asInt(h.amount, 0));
          const dt = toIsoOrNow(h.date);
          if (amt <= 0) continue;
          run('INSERT INTO savings_deposits (user_id, amount, date) VALUES (?,?,?)', user.id, amt, dt);
        }
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      return json(res, 200, { ok: true });
    }

    if (req.method === 'POST' && url.pathname === '/api/register') {
      const body = await readBody(req);
      const fullName = String(body.fullName || '').trim();
      const username = String(body.username || '').trim();
      const email = normalizeEmail(body.email);
      const password = String(body.password || '');
      if (!fullName || !username || !email || !password) return json(res, 400, { message: 'Semua field wajib diisi.' });
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json(res, 400, { message: 'Format email tidak valid.' });
      if (password.length < 6) return json(res, 400, { message: 'Password minimal 6 karakter.' });
      const existing = row('SELECT id FROM users WHERE email = ? OR username = ? LIMIT 1', email, username);
      if (existing) return json(res, 409, { message: 'Email/Username sudah terdaftar' });
      const salt = crypto.randomBytes(8).toString('hex');
      run('INSERT INTO users (full_name, username, email, password_hash, salt, created_at) VALUES (?,?,?,?,?,?)', fullName, username, email, hashPassword(password, salt), salt, new Date().toISOString());
      return json(res, 201, { user: { fullName, username, email } });
    }

    if (req.method === 'POST' && url.pathname === '/api/login') {
      const body = await readBody(req);
      const identifier = String(body.identifier || '').trim().toLowerCase();
      const password = String(body.password || '');
      if (!identifier || !password) return json(res, 400, { message: 'User/Email dan password wajib diisi.' });
      const u = row('SELECT full_name, username, email, password_hash, salt FROM users WHERE LOWER(email)=? OR LOWER(username)=? LIMIT 1', identifier, identifier);
      if (!u || u.password_hash !== hashPassword(password, u.salt)) return json(res, 401, { message: 'User/Email atau password salah' });
      return json(res, 200, { user: { fullName: u.full_name, username: u.username, email: u.email }, csrf: csrfToken });
    }

    if (req.method === 'POST' && url.pathname === '/api/pin-reset/request') {
      const body = await readBody(req);
      const email = normalizeEmail(body.email);
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json(res, 400, { message: 'Format email tidak valid.' });
      const code = String(Math.floor(1000 + Math.random() * 9000));
      otps.set(email, { code, expiresAt: Date.now() + 5 * 60 * 1000 });
      console.log(`[DOKA] OTP for ${email}: ${code}`);
      return json(res, 200, { ok: true, message: 'OTP dikirim (mock).' });
    }

    if (req.method === 'POST' && url.pathname === '/api/change-password') {
      const body = await readBody(req);
      const email = normalizeEmail(body.email);
      const oldPassword = String(body.oldPassword || '');
      const newPassword = String(body.newPassword || '');
      if (!email) return json(res, 400, { ok: false, message: 'Email wajib diisi.' });
      if (newPassword.length < 6) return json(res, 400, { ok: false, message: 'Password baru minimal 6 karakter.' });
      const u = row('SELECT * FROM users WHERE email=? LIMIT 1', email);
      if (!u) return json(res, 404, { ok: false, message: 'Akun tidak ditemukan.' });
      const ok = hashPassword(oldPassword, u.salt) === u.password_hash;
      if (!ok) return json(res, 401, { ok: false, message: 'Password saat ini salah.' });
      const salt = crypto.randomBytes(8).toString('hex');
      const hash = hashPassword(newPassword, salt);
      run('UPDATE users SET password_hash=?, salt=? WHERE id=?', hash, salt, u.id);
      return json(res, 200, { ok: true });
    }

    if (req.method === 'POST' && url.pathname === '/api/reset-password') {
      const body = await readBody(req);
      const email = normalizeEmail(body.email);
      const newPassword = String(body.newPassword || '');
      if (!email) return json(res, 400, { ok: false, message: 'Email wajib diisi.' });
      if (newPassword.length < 6) return json(res, 400, { ok: false, message: 'Password baru minimal 6 karakter.' });
      const u = row('SELECT id FROM users WHERE email=? LIMIT 1', email);
      if (!u) return json(res, 404, { ok: false, message: 'Akun tidak ditemukan.' });
      const salt = crypto.randomBytes(8).toString('hex');
      const hash = hashPassword(newPassword, salt);
      run('UPDATE users SET password_hash=?, salt=? WHERE email=?', hash, salt, email);
      return json(res, 200, { ok: true });
    }

    if (req.method === 'POST' && url.pathname === '/api/delete-account') {
      const body = await readBody(req);
      const email = normalizeEmail(body.email);
      if (!email) return json(res, 400, { ok: false, message: 'Email wajib diisi.' });
      const user = getUserByEmail(email);
      db.exec('BEGIN');
      try {
        if (user) {
          run('DELETE FROM transactions WHERE user_id=?', user.id);
          run('DELETE FROM wallets WHERE user_id=?', user.id);
          run('DELETE FROM savings_deposits WHERE user_id=?', user.id);
          run('DELETE FROM user_plans WHERE user_id=?', user.id);
          run('DELETE FROM users WHERE id=?', user.id);
        } else {
          run('DELETE FROM users WHERE email=?', email);
        }
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      return json(res, 200, { ok: true });
    }

    if (req.method === 'POST' && url.pathname === '/api/pin-reset/verify') {
      const body = await readBody(req);
      const otp = String(body.otp || '').trim();
      if (!/^\d{4,6}$/.test(otp)) return json(res, 400, { ok: false, message: 'Kode OTP salah atau kedaluwarsa' });
      return json(res, 200, { ok: true });
    }
    if (req.method === 'POST' && (url.pathname === '/dompet/hapus' || url.pathname === '/api/dompet/hapus')) {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const walletId = String(body.id || '').trim();
      if (!walletId) return json(res, 400, { ok: false, message: 'ID dompet wajib.' });
      db.exec('BEGIN');
      try {
        run('DELETE FROM transactions WHERE wallet_id=? AND user_id=?', walletId, user.id);
        run('DELETE FROM wallets WHERE id=? AND user_id=?', walletId, user.id);
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      return json(res, 200, { ok: true, id: walletId });
    }

    if (req.method === 'POST' && (url.pathname === '/dompet/simpan' || url.pathname === '/api/dompet/simpan')) {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const name = String(body.name || '').trim();
      const type = String(body.type || 'other').trim();
      const balance = Math.max(0, asInt(body.balance, 0));
      const colorKey = String(body.colorKey || 'purple').trim();
      if (!name) return json(res, 400, { ok: false, message: 'Nama dompet wajib diisi.' });
      const walletId = String(body.id || id('w'));
      const now = new Date().toISOString();
      // prevent overwriting another user's wallet
      const own = row('SELECT id FROM wallets WHERE id=? AND (user_id=? OR user_id IS NULL) LIMIT 1', walletId, user.id);
      let finalId = walletId;
      if (own) {
        run('UPDATE wallets SET user_id=?, name=?, type=?, balance=?, color_key=?, updated_at=? WHERE id=?', user.id, name, type, balance, colorKey, now, walletId);
      } else {
        // if id exists for different user, generate a new id
        const exists = row('SELECT id FROM wallets WHERE id=? LIMIT 1', walletId);
        finalId = exists ? id('w') : walletId;
        run('INSERT INTO wallets (id,user_id,name,type,balance,color_key,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?)', finalId, user.id, name, type, balance, colorKey, now, now);
      }
      const wallet = row('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', finalId, user.id);
      return json(res, 200, { ok: true, wallet, csrf: csrfToken });
    }

    if (req.method === 'POST' && (url.pathname === '/transaksi/simpan' || url.pathname === '/api/transaksi/simpan')) {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const title = String(body.title || '').trim();
      const amount = Math.max(0, asInt(body.amount, 0));
      const kind = String(body.kind || 'expense') === 'income' ? 'income' : 'expense';
      const category = String(body.category || 'Lainnya').trim();
      const walletId = String(body.walletId || '').trim();
      const date = toIsoOrNow(body.date);
      const note = body.note ? String(body.note) : null;
      if (!title) return json(res, 400, { ok: false, message: 'Judul transaksi wajib diisi.' });
      if (amount <= 0) return json(res, 400, { ok: false, message: 'Nominal harus lebih dari 0.' });
      const w = row('SELECT id FROM wallets WHERE id=? AND user_id=? LIMIT 1', walletId, user.id);
      if (!w) return json(res, 400, { ok: false, message: 'Dompet tidak ditemukan.' });
      const txnId = String(body.id || id('t'));
      const now = new Date().toISOString();
      db.exec('BEGIN');
      try {
        run('INSERT INTO transactions (id,user_id,wallet_id,title,amount,kind,category,note,date,created_at) VALUES (?,?,?,?,?,?,?,?,?,?)', txnId, user.id, walletId, title, amount, kind, category, note, date, now);
        const delta = kind === 'income' ? amount : -amount;
        run('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', delta, now, walletId, user.id);
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      const txn = row('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE id=? AND user_id=? LIMIT 1', txnId, user.id);
      const wallet = row('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', walletId, user.id);
      if (txn) txn.date = toIsoOrNow(txn.date);
      return json(res, 200, { ok: true, txn, wallet, csrf: csrfToken });
    }

    if (req.method === 'POST' && (url.pathname === '/transaksi/update' || url.pathname === '/api/transaksi/update')) {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const txnId = String(body.id || '').trim();
      const title = String(body.title || '').trim();
      const amount = Math.max(0, asInt(body.amount, 0));
      const kind = String(body.kind || 'expense') === 'income' ? 'income' : 'expense';
      const category = String(body.category || 'Lainnya').trim();
      const walletId = String(body.walletId || '').trim();
      const date = toIsoOrNow(body.date);
      const note = body.note ? String(body.note) : null;
      if (!txnId) return json(res, 400, { ok: false, message: 'ID transaksi wajib.' });
      if (!title) return json(res, 400, { ok: false, message: 'Judul transaksi wajib diisi.' });
      if (amount <= 0) return json(res, 400, { ok: false, message: 'Nominal harus lebih dari 0.' });
      const now = new Date().toISOString();
      db.exec('BEGIN');
      try {
        const prev = row('SELECT id,wallet_id,amount,kind FROM transactions WHERE id=? AND user_id=? LIMIT 1', txnId, user.id);
        if (!prev) { db.exec('ROLLBACK'); return json(res, 404, { ok: false, message: 'Transaksi tidak ditemukan.' }); }
        const rollback = prev.kind === 'income' ? -Number(prev.amount) : Number(prev.amount);
        run('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', rollback, now, prev.wallet_id, user.id);
        const w = row('SELECT id FROM wallets WHERE id=? AND user_id=? LIMIT 1', walletId, user.id);
        if (!w) { db.exec('ROLLBACK'); return json(res, 400, { ok: false, message: 'Dompet tidak ditemukan.' }); }
        run('UPDATE transactions SET wallet_id=?, title=?, amount=?, kind=?, category=?, note=?, date=? WHERE id=? AND user_id=?', walletId, title, amount, kind, category, note, date, txnId, user.id);
        const delta = kind === 'income' ? amount : -amount;
        run('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', delta, now, walletId, user.id);
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      const txn = row('SELECT id,wallet_id AS walletId,title,amount,kind,category,note,date FROM transactions WHERE id=? AND user_id=? LIMIT 1', txnId, user.id);
      const wallet = row('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', walletId, user.id);
      if (txn) txn.date = toIsoOrNow(txn.date);
      return json(res, 200, { ok: true, txn, wallet, csrf: csrfToken });
    }

    if (req.method === 'POST' && (url.pathname === '/transaksi/hapus' || url.pathname === '/api/transaksi/hapus')) {
      const body = await readBody(req);
      const user = getUserByEmail(body.email);
      if (!user) return json(res, 401, { ok: false, message: 'User tidak ditemukan / email wajib.' });
      const txnId = String(body.id || '').trim();
      if (!txnId) return json(res, 400, { ok: false, message: 'ID transaksi wajib.' });
      let walletId = null;
      const now = new Date().toISOString();
      db.exec('BEGIN');
      try {
        const prev = row('SELECT id,wallet_id,amount,kind FROM transactions WHERE id=? AND user_id=? LIMIT 1', txnId, user.id);
        if (!prev) { db.exec('ROLLBACK'); return json(res, 404, { ok: false, message: 'Transaksi tidak ditemukan.' }); }
        walletId = prev.wallet_id;
        const rollback = prev.kind === 'income' ? -Number(prev.amount) : Number(prev.amount);
        run('UPDATE wallets SET balance = balance + ?, updated_at=? WHERE id=? AND user_id=?', rollback, now, prev.wallet_id, user.id);
        run('DELETE FROM transactions WHERE id=? AND user_id=?', txnId, user.id);
        db.exec('COMMIT');
      } catch (e) {
        try { db.exec('ROLLBACK'); } catch (_) {}
        throw e;
      }
      const wallet = row('SELECT id,name,type,balance,color_key AS colorKey FROM wallets WHERE id=? AND user_id=? LIMIT 1', walletId, user.id);
      return json(res, 200, { ok: true, id: txnId, wallet: wallet || null, csrf: csrfToken });
    }

    return json(res, 404, { message: 'Not found' });
  } catch (e) {
    console.error(e);
    return json(res, 500, { ok: false, message: 'Server/DB error', detail: String(e.message || e) });
  }
});

try {
  initDb();
  server.listen(PORT, () => console.log(`DOKA backend (SQLite) listening on http://localhost:${PORT} | db: ${DB_PATH}`));
} catch (e) {
  console.error('Gagal inisialisasi SQLite:', e.message);
  console.error('Cek env DB_PATH (opsional) dan izin tulis folder database.');
  process.exit(1);
}