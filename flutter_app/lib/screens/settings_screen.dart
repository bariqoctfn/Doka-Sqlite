import 'package:flutter/material.dart';
import '../state/app_controller.dart';
import '../state/auth_state.dart';
import '../state/finance_controller.dart';
import '../services/recap_pdf_service.dart';
import '../models/finance.dart';
import '../services/secure_store.dart';
import '../i18n/strings.dart';

class SettingsScreen extends StatefulWidget {
  final AppController controller;
  final FinanceController finance;
  const SettingsScreen({super.key, required this.controller, required this.finance});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notif = true;
  bool _biometric = false;
  final _store = LocalSecureStore();

  static String _rp(int value) {
    final s = value.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1) buf.write('.');
    }
    return '${value < 0 ? '-' : ''}Rp $buf';
  }

  @override
  void initState() {
    super.initState();
    _notif = widget.finance.notifEnabled;
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final bio = await _store.get('doka_bio');
    if (!mounted) return;
    setState(() {
      _notif = widget.finance.notifEnabled;
      if (bio != null) _biometric = bio == '1';
    });
  }

  Future<void> _saveName(String v) async {
    await widget.controller.updateDisplayName(v);
  }
  Future<void> _setNotif(bool v) async { _notif = v; await widget.finance.setNotifEnabled(v); setState((){}); }
  Future<bool> _setBio(bool v) async {
    if (v) {
      final available = await widget.controller.isBiometricAvailable();
      if (!available) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.langCode == 'en' ? 'Biometric is not available on this device.' : 'Biometrik tidak tersedia di perangkat ini.')));
        }
        return false;
      }
      final ok = await widget.controller.biometric.authenticate(
        reason: S.langCode == 'en' ? 'Confirm fingerprint to enable biometric' : 'Konfirmasi sidik jari untuk mengaktifkan biometrik',
      );
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.langCode == 'en' ? 'Biometric confirmation failed.' : 'Konfirmasi sidik jari gagal.')));
        }
        return false;
      }
    }
    _biometric = v;
    await _store.set('doka_bio', v ? '1' : '0');
    if (mounted) setState((){});
    return true;
  }
  Future<void> _setLang(String v) async { await widget.controller.setLanguage(v); setState((){}); }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        if (c.state.session != 'active' || c.screen != ScreenId.home) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
          });
        }
        final name = c.state.user?.fullName ?? 'Pengguna';
        final email = c.state.user?.email ?? '-';
        return Scaffold(
          backgroundColor: const Color(0xFFF4F4F6),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 10, 16, 60),
                decoration: const BoxDecoration(color: Color(0xFF5B21B6), borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
                child: Row(children: [
                  _circleBack(context),
                  Expanded(child: Center(child: Text(S.settingsTitle, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)))),
                  const SizedBox(width: 40, child: Icon(Icons.contactless, color: Colors.white70, size: 22)),
                ]),
              ),
              Transform.translate(
                offset: const Offset(0, -38),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 12, offset: const Offset(0, 4))]),
                  child: Column(children: [
                    CircleAvatar(radius: 34, backgroundColor: const Color(0xFFEDE9FE), child: Text(_initials(name), style: const TextStyle(color: Color(0xFF5B21B6), fontWeight: FontWeight.w800, fontSize: 20))),
                    const SizedBox(height: 10),
                    Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E))),
                    const SizedBox(height: 2),
                    Text(email, style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                  ]),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    _menuItem(Icons.edit_outlined, S.profileData, () => _open(context, ProfileDataPage(name: name, email: email, onSaveName: _saveName, finance: widget.finance, controller: c))),
                    _menuItem(Icons.person_outline, S.appSettings, () => _open(context, AppSettingsPage(email: email, notif: _notif, language: c.language, onNotif: _setNotif, onLang: _setLang))),
                    _menuItem(Icons.shield_outlined, S.accountSecurity, () => _open(context, SecurityPage(controller: c, biometric: _biometric, onBio: _setBio))),
                    _menuItem(Icons.description_outlined, 'e-Statement', () => _open(context, EStatementPage(finance: widget.finance))),
                    _menuItem(Icons.info_outline, S.helpInfo, () => _open(context, const HelpInfoPage())),
                    const SizedBox(height: 24),
                    Center(child: TextButton(onPressed: () async { await c.logout(); if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst); }, child: Text(S.logout, style: const TextStyle(color: Color(0xFF5B21B6), fontWeight: FontWeight.w700, fontSize: 16)))),
                    const SizedBox(height: 4),
                    Center(child: Text(S.version, style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12))),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _menuItem(IconData icon, String title, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 2))]),
          child: Row(children: [
            Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: const Color(0xFF374151), size: 20)),
            const SizedBox(width: 14),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E)))),
            const Icon(Icons.chevron_right, color: Color(0xFF9CA3AF)),
          ]),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  static Widget _circleBack(BuildContext context) => InkWell(onTap: () => Navigator.pop(context), borderRadius: BorderRadius.circular(999), child: Container(width: 40, height: 40, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.arrow_back, color: Color(0xFF1F1B2E))));

  static String _initials(String name) { final parts = name.trim().split(RegExp(r'\s+')).where((e)=>e.isNotEmpty).toList(); if (parts.isEmpty) return 'U'; if (parts.length==1) return parts.first.substring(0,1).toUpperCase(); return (parts[0][0]+parts[1][0]).toUpperCase(); }
}

class _SubHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  const _SubHeader({required this.title, this.subtitle});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 10, 16, 20),
      decoration: const BoxDecoration(color: Color(0xFF5B21B6), borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [_SettingsScreenState._circleBack(context), const SizedBox(width: 12), Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))), const Icon(Icons.contactless, color: Colors.white70, size: 22)]),
        if (subtitle != null) ...[const SizedBox(height: 8), Padding(padding: const EdgeInsets.only(left: 52), child: Text(subtitle!, style: const TextStyle(color: Colors.white70, fontSize: 12)))],
      ]),
    );
  }
}

class _CardItem extends StatelessWidget {
  final IconData icon; final String title; final String? subtitle; final Widget? trailing; final VoidCallback? onTap; final bool danger;
  const _CardItem({required this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.danger = false});
  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFDC2626) : const Color(0xFF374151);
    final titleColor = danger ? const Color(0xFFDC2626) : const Color(0xFF1F1B2E);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: danger ? const Color(0xFFFEE2E2) : const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)), child: Icon(icon, color: color)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: titleColor)), if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)))]])),
          trailing ?? (onTap != null ? Icon(Icons.chevron_right, color: danger ? const Color(0xFFFCA5A5) : const Color(0xFF9CA3AF)) : const SizedBox.shrink()),
        ]),
      )),
    );
  }
}

class ProfileDataPage extends StatefulWidget {
  final String name; final String email; final Future<void> Function(String) onSaveName; final FinanceController finance; final AppController controller;
  const ProfileDataPage({super.key, required this.name, required this.email, required this.onSaveName, required this.finance, required this.controller});
  @override
  State<ProfileDataPage> createState() => _ProfileDataPageState();
}
class _ProfileDataPageState extends State<ProfileDataPage> {
  late String name = widget.name;
  @override
  Widget build(BuildContext context) {
    final isEn = S.langCode == 'en';
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F6),
      body: Column(children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 10, 16, 24),
          decoration: const BoxDecoration(color: Color(0xFF5B21B6), borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
          child: Column(children: [
            Row(children: [_SettingsScreenState._circleBack(context), const SizedBox(width: 12), Expanded(child: Text(S.profileData, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))), const Icon(Icons.contactless, color: Colors.white70, size: 22)]),
            const SizedBox(height: 18),
            CircleAvatar(radius: 34, backgroundColor: const Color(0xFFEDE9FE), child: Text(_SettingsScreenState._initials(name), style: const TextStyle(color: Color(0xFF5B21B6), fontWeight: FontWeight.w800, fontSize: 20))),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              InkWell(onTap: _editName, child: const Icon(Icons.edit_outlined, color: Colors.white, size: 18)),
            ]),
            const SizedBox(height: 4),
            Text(widget.email, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ),
        Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(S.manageYourData, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF374151)))),
          _CardItem(icon: Icons.account_balance_wallet_outlined, title: S.emoneyData, subtitle: S.emoneyDataSub, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WalletsManagePage(finance: widget.finance)))),
          const SizedBox(height: 18),
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(isEn ? 'Account data' : 'Data akun', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF374151)))),
          _CardItem(
            icon: Icons.restart_alt,
            title: isEn ? 'Reset data' : 'Reset data',
            subtitle: isEn ? 'Clear wallets/transactions/savings for this account' : 'Hapus dompet/transaksi/tabungan akun ini (mulai dari 0)',
            onTap: _confirmResetData,
          ),
          _CardItem(
            icon: Icons.delete_outline,
            title: isEn ? 'Delete account' : 'Hapus akun',
            subtitle: isEn ? 'Delete this account and its local data' : 'Hapus akun ini beserta data lokalnya',
            danger: true,
            onTap: _confirmDeleteAccount,
          ),
        ])),
      ]),
    );
  }

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: name);
    final res = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: Text(S.editProfileName), content: TextField(controller: ctrl, decoration: InputDecoration(hintText: S.fullNameHint)), actions: [TextButton(onPressed: ()=>Navigator.pop(ctx), child: Text(S.cancel)), ElevatedButton(onPressed: ()=>Navigator.pop(ctx, ctrl.text.trim()), child: Text(S.save))]));
    if (res != null && res.isNotEmpty) { await widget.onSaveName(res); setState(()=>name = res); }
  }

  Future<void> _confirmResetData() async {
    final isEn = S.langCode == 'en';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(isEn ? 'Reset data?' : 'Reset data?'),
      content: Text(isEn ? 'This will clear wallets, transactions, budget, and savings for this account. This cannot be undone.' : 'Ini akan menghapus dompet, transaksi, anggaran, dan tabungan akun ini. Tidak bisa dibatalkan.'),
      actions: [
        TextButton(onPressed: ()=>Navigator.pop(ctx,false), child: Text(S.cancel)),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white), onPressed: ()=>Navigator.pop(ctx,true), child: Text(isEn ? 'Reset' : 'Reset')),
      ],
    ));
    if (ok != true) return;
    await widget.finance.resetData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEn ? 'Account data has been reset.' : 'Data akun berhasil direset.')));
  }

  Future<void> _confirmDeleteAccount() async {
    final isEn = S.langCode == 'en';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(isEn ? 'Delete account?' : 'Hapus akun?'),
      content: Text(isEn ? 'This will delete this account and its local data from this device. This cannot be undone.' : 'Ini akan menghapus akun ini dan data lokalnya dari perangkat ini. Tidak bisa dibatalkan.'),
      actions: [
        TextButton(onPressed: ()=>Navigator.pop(ctx,false), child: Text(S.cancel)),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white), onPressed: ()=>Navigator.pop(ctx,true), child: Text(isEn ? 'Delete' : 'Hapus')),
      ],
    ));
    if (ok != true) return;
    final email = widget.email;
    await widget.finance.deleteDataForEmail(email);
    await widget.controller.deleteAccount();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }
}

class AppSettingsPage extends StatefulWidget {
  final String email; final bool notif; final String language; final Future<void> Function(bool) onNotif; final Future<void> Function(String) onLang;
  const AppSettingsPage({super.key, required this.email, required this.notif, required this.language, required this.onNotif, required this.onLang});
  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}
class _AppSettingsPageState extends State<AppSettingsPage> {
  late bool notif = widget.notif;
  late String language = widget.language;
  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: const Color(0xFFF4F4F6), body: Column(children: [
      _SubHeader(title: S.appSettings),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        _CardItem(icon: Icons.email_outlined, title: S.emailLabel, subtitle: widget.email),
        _CardItem(icon: Icons.notifications_none, title: S.notifLabel, subtitle: notif ? S.on : S.off, trailing: Switch(value: notif, activeColor: const Color(0xFF5B21B6), onChanged: (v) async { setState(()=>notif=v); await widget.onNotif(v); })),
        _CardItem(icon: Icons.language, title: S.language, subtitle: language, onTap: () async { final v = language == 'Indonesia' ? 'English' : 'Indonesia'; setState(()=>language=v); await widget.onLang(v); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.langSetTo))); }),
      ])),
    ]));
  }
}

class SecurityPage extends StatefulWidget {
  final AppController controller; final bool biometric; final Future<bool> Function(bool) onBio;
  const SecurityPage({super.key, required this.controller, required this.biometric, required this.onBio});
  @override
  State<SecurityPage> createState() => _SecurityPageState();
}
class _SecurityPageState extends State<SecurityPage> {
  late bool biometric = widget.biometric;
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(animation: widget.controller, builder: (context, _) {
      final pinEnabled = widget.controller.state.pin.enabled;
      return Scaffold(backgroundColor: const Color(0xFFF4F4F6), body: Column(children: [
        _SubHeader(title: S.accountSecurity),
        Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
          _CardItem(icon: Icons.fingerprint, title: S.biometricLabel, subtitle: biometric ? S.on : S.off, trailing: Switch(value: biometric, activeColor: const Color(0xFF5B21B6), onChanged: (v) async {
            final ok = await widget.onBio(v);
            if (!mounted) return;
            if (ok) { setState(()=>biometric=v); }
            else { setState(()=>biometric=false); }
          })),
          _CardItem(icon: Icons.shield_outlined, title: S.pinTitle, subtitle: pinEnabled ? S.on : S.notActive, trailing: Switch(value: pinEnabled, activeColor: const Color(0xFF5B21B6), onChanged: (v) async { if (v) { await widget.controller.enablePinFromHome(); } else { await widget.controller.disablePin(); } })),
          _CardItem(icon: Icons.lock_outline, title: S.passwordLabel, subtitle: S.passwordSub, onTap: () async {
            final oldCtrl = TextEditingController();
            final newCtrl = TextEditingController();
            final confCtrl = TextEditingController();
            final ok = await showDialog<bool>(context: context, builder: (ctx) {
              String? err;
              return StatefulBuilder(builder: (ctx, setS) => AlertDialog(
                title: Text(S.changePassword),
                content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: oldCtrl, obscureText: true, decoration: InputDecoration(labelText: S.oldPassword)),
                  const SizedBox(height: 10),
                  TextField(controller: newCtrl, obscureText: true, decoration: InputDecoration(labelText: S.newPassword)),
                  const SizedBox(height: 10),
                  TextField(controller: confCtrl, obscureText: true, decoration: InputDecoration(labelText: S.confirmNewPassword)),
                  if (err != null) ...[const SizedBox(height: 8), Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12))],
                ])),
                actions: [
                  TextButton(onPressed: ()=>Navigator.pop(ctx, false), child: Text(S.cancel)),
                  ElevatedButton(onPressed: () async {
                    if (newCtrl.text.trim().length < 6) { setS(()=>err = S.passwordTooShort); return; }
                    if (newCtrl.text != confCtrl.text) { setS(()=>err = S.passwordMismatch); return; }
                    final res = await widget.controller.changePassword(oldCtrl.text, newCtrl.text.trim());
                    if (res != null) { setS(()=>err = res); return; }
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  }, child: Text(S.save)),
                ],
              ));
            });
            if (ok == true && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.passwordChanged)));
            }
          }),
        ])),
      ]));
    });
  }
}

class EStatementPage extends StatelessWidget {
  final FinanceController finance;
  const EStatementPage({super.key, required this.finance});

  String _monthName(int m) {
    const id = ['Januari','Februari','Maret','April','Mei','Juni','Juli','Agustus','September','Oktober','November','Desember'];
    const en = ['January','February','March','April','May','June','July','August','September','October','November','December'];
    final list = S.langCode == 'en' ? en : id;
    return list[(m - 1).clamp(0, 11)];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: const Color(0xFFF4F4F6), body: Column(children: [
      const _SubHeader(title: 'e-Statement'),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        _CardItem(icon: Icons.history, title: S.history, subtitle: S.historySub, onTap: () {
          showModalBottomSheet(context: context, showDragHandle: true, backgroundColor: Colors.white, isScrollControlled: true, builder: (ctx) {
            final txns = finance.txns;
            return SizedBox(height: MediaQuery.of(ctx).size.height * 0.7, child: ListView(padding: const EdgeInsets.all(16), children: [
              Text(S.history, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              if (txns.isEmpty) Text(S.langCode == 'en' ? 'No transactions yet.' : 'Belum ada transaksi.'),
              ...txns.map((t) => ListTile(contentPadding: EdgeInsets.zero, title: Text(t.title), subtitle: Text('${t.category} - ${t.kind == 'income' ? (S.langCode == 'en' ? 'Income' : 'Pemasukan') : (S.langCode == 'en' ? 'Expense' : 'Pengeluaran')} - ${_fmtDate(t.date)}'), trailing: Text(_fmtRp(t.amount), style: TextStyle(color: t.kind=='income'?const Color(0xFF059669):const Color(0xFFE11D48), fontWeight: FontWeight.w700)))),
            ]));
          });
        }),
        _CardItem(icon: Icons.bar_chart_rounded, title: S.langCode == 'en' ? 'Monthly Financial Recap' : 'Rekap Keuangan Tiap Bulan', subtitle: S.langCode == 'en' ? 'Income and expense summary per month (max 6 months) + PDF' : 'Ringkasan pemasukan dan pengeluaran per bulan (maks. 6 bulan) + PDF', onTap: () {
          final txns = finance.txns;
          final now = DateTime.now();
          final months = <DateTime>[];
          for (int i = 0; i < 6; i++) {
            final d = DateTime(now.year, now.month - i, 1);
            months.add(DateTime(d.year, d.month, 1));
          }
          final map = <String, Map<String, int>>{};
          for (final t in txns) {
            final key = '${t.date.year}-${t.date.month.toString().padLeft(2, '0')}';
            map.putIfAbsent(key, () => {'income': 0, 'expense': 0});
            map[key]![t.kind == 'income' ? 'income' : 'expense'] = (map[key]![t.kind == 'income' ? 'income' : 'expense'] ?? 0) + t.amount;
          }
          showModalBottomSheet(context: context, showDragHandle: true, backgroundColor: Colors.white, isScrollControlled: true, builder: (ctx) {
            return SizedBox(height: MediaQuery.of(ctx).size.height * 0.78, child: ListView(padding: const EdgeInsets.all(16), children: [
              Text(S.langCode == 'en' ? 'Monthly Financial Recap' : 'Rekap Keuangan Tiap Bulan', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(S.langCode == 'en' ? 'Shows last 6 months. Download monthly PDF with full transactions.' : 'Menampilkan 6 bulan terakhir. Unduh PDF bulanan beserta seluruh transaksi.', style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
              const SizedBox(height: 12),
              ...months.map((m) {
                final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
                final income = map[key]?['income'] ?? 0;
                final expense = map[key]?['expense'] ?? 0;
                final monthTxns = txns.where((t) => t.date.year == m.year && t.date.month == m.month).toList();
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFF8F8FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E7EB))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${_monthName(m.month)} ${m.year}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E)))),
                      TextButton.icon(
                        onPressed: () async {
                          await shareMonthlyRecapPdf(
                            year: m.year,
                            month: m.month,
                            txns: monthTxns,
                            en: S.langCode == 'en',
                            walletNameById: (id) => finance.walletById(id)?.name,
                          );
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        label: const Text('PDF'),
                        style: TextButton.styleFrom(foregroundColor: const Color(0xFF5B21B6), padding: const EdgeInsets.symmetric(horizontal: 8)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(child: Text(S.langCode == 'en' ? 'Income' : 'Pemasukan', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12))),
                      Text(_fmtRp(income), style: const TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(child: Text(S.langCode == 'en' ? 'Expense' : 'Pengeluaran', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12))),
                      Text(_fmtRp(expense), style: const TextStyle(color: Color(0xFFE11D48), fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(child: Text(S.langCode == 'en' ? 'Balance' : 'Selisih', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12))),
                      Text(_fmtRp(income - expense), style: const TextStyle(color: Color(0xFF1F1B2E), fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 4),
                    Text(S.langCode == 'en' ? '${monthTxns.length} transaction(s)' : '${monthTxns.length} transaksi', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                  ]),
                );
              }),
            ]));
          });
        }),
        _CardItem(icon: Icons.savings_outlined, title: S.langCode == 'en' ? 'Savings Plan History' : 'Riwayat Rencana Tabungan', subtitle: S.langCode == 'en' ? 'Completed and previous savings plans' : 'Rencana tabungan yang sudah tercapai/sebelumnya', onTap: () {
          final s = finance.savings;
          final completed = s.completedPlans.reversed.toList();
          showModalBottomSheet(context: context, showDragHandle: true, backgroundColor: Colors.white, isScrollControlled: true, builder: (ctx) {
            return SizedBox(height: MediaQuery.of(ctx).size.height * 0.7, child: ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                Expanded(child: Text(S.langCode == 'en' ? 'Savings Plan History' : 'Riwayat Rencana Tabungan', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                if (s.history.isNotEmpty || s.completedPlans.isNotEmpty)
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await showDialog<bool>(context: ctx, builder: (dctx) => AlertDialog(
                        title: Text(S.langCode == 'en' ? 'Delete savings history?' : 'Hapus riwayat tabungan?'),
                        content: Text(S.langCode == 'en' ? 'All savings deposit history and completed plan history will be deleted.' : 'Semua riwayat setoran tabungan dan riwayat rencana selesai akan dihapus.'),
                        actions: [
                          TextButton(onPressed: ()=>Navigator.pop(dctx,false), child: Text(S.cancel)),
                          ElevatedButton(onPressed: ()=>Navigator.pop(dctx,true), child: Text(S.delete)),
                        ],
                      ));
                      if (ok == true) {
                        await finance.clearSavingsHistory();
                        if (ctx.mounted) Navigator.pop(ctx);
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(S.langCode == 'en' ? 'Delete history' : 'Hapus riwayat'),
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                  ),
              ]),
              const SizedBox(height: 12),
              if (s.target > 0) Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFFF5F3FF), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFDDD6FE))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(S.langCode == 'en' ? 'Active Plan' : 'Rencana Aktif', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF5B21B6))),
                  const SizedBox(height: 6),
                  Text('${S.savingsTarget}: ${_fmtRp(s.target)}'),
                  Text('${S.langCode == 'en' ? 'Saved' : 'Terkumpul'}: ${_fmtRp(s.saved)}'),
                  Text('${S.langCode == 'en' ? 'Period' : 'Periode'}: ${s.period}'),
                ]),
              ),
              if (completed.isEmpty)
                Text(S.langCode == 'en' ? 'No completed savings plans yet.' : 'Belum ada riwayat rencana tabungan yang tercapai.')
              else
                ...completed.map((cp) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFF8F8FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E7EB))),
                  child: Row(children: [
                    const Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${S.savingsTarget} ${_fmtRp(cp.target)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E))),
                      const SizedBox(height: 2),
                      Text('${S.langCode == 'en' ? 'Reached' : 'Tercapai'} ${_fmtDate(cp.completedAt)} - ${cp.period}', style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                    ])),
                    Text(_fmtRp(cp.saved), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                  ]),
                )),
            ]));
          });
        }),
        _CardItem(icon: Icons.account_balance_wallet_outlined, title: S.langCode == 'en' ? 'Budget History' : 'Riwayat Anggaran', subtitle: S.langCode == 'en' ? 'Monthly budget usage history' : 'Riwayat pemakaian anggaran bulanan', onTap: () {
          final budget = finance.monthlyBudget;
          final txns = finance.txns.where((t) => t.kind == 'expense').toList();
          final map = <String, int>{};
          for (final t in txns) {
            final key = '${t.date.year}-${t.date.month.toString().padLeft(2, '0')}';
            map[key] = (map[key] ?? 0) + t.amount;
          }
          final keys = map.keys.toList()..sort((a,b)=>b.compareTo(a));
          showModalBottomSheet(context: context, showDragHandle: true, backgroundColor: Colors.white, isScrollControlled: true, builder: (ctx) {
            return SizedBox(height: MediaQuery.of(ctx).size.height * 0.7, child: ListView(padding: const EdgeInsets.all(16), children: [
              Text(S.langCode == 'en' ? 'Budget History' : 'Riwayat Anggaran', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('${S.langCode == 'en' ? 'Current monthly budget' : 'Anggaran bulanan saat ini'}: ${budget > 0 ? _fmtRp(budget) : (S.langCode == 'en' ? 'Not set' : 'Belum diatur')}', style: const TextStyle(color: Color(0xFF6B7280))),
              const SizedBox(height: 12),
              if (keys.isEmpty) Text(S.langCode == 'en' ? 'No expense history yet.' : 'Belum ada riwayat pengeluaran.'),
              ...keys.map((k) {
                final parts = k.split('-');
                final y = int.tryParse(parts[0]) ?? 0;
                final mo = int.tryParse(parts[1]) ?? 1;
                final spent = map[k] ?? 0;
                final over = budget > 0 && spent >= budget;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFF8F8FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5E7EB))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${_monthName(mo)} $y', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E)))),
                      if (budget > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: over ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(999)), child: Text(over ? (S.langCode == 'en' ? 'Over' : 'Melebihi') : (S.langCode == 'en' ? 'Safe' : 'Aman'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: over ? const Color(0xFFDC2626) : const Color(0xFF16A34A)))),
                    ]),
                    const SizedBox(height: 8),
                    Text('${S.langCode == 'en' ? 'Total expense' : 'Total pengeluaran'}: ${_fmtRp(spent)}', style: const TextStyle(color: Color(0xFF374151))),
                    if (budget > 0) Text('${S.langCode == 'en' ? 'Budget' : 'Anggaran'}: ${_fmtRp(budget)}', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
                  ]),
                );
              }),
            ]));
          });
        }),
      ])),
    ]));
  }
}

class HelpInfoPage extends StatelessWidget {
  const HelpInfoPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(backgroundColor: const Color(0xFFF4F4F6), body: Column(children: [
      _SubHeader(title: S.helpInfo),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        _CardItem(icon: Icons.info_outline, title: S.aboutDoka, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InfoDetailPage(type: 'tentang')))),
        _CardItem(icon: Icons.privacy_tip_outlined, title: S.privacySecurity, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InfoDetailPage(type: 'privasi')))),
        _CardItem(icon: Icons.school_outlined, title: S.devInfo, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InfoDetailPage(type: 'pengembangan')))),
      ])),
    ]));
  }
}

class InfoDetailPage extends StatelessWidget {
  final String type;
  const InfoDetailPage({super.key, required this.type});
  @override
  Widget build(BuildContext context) {
    String title; String body;
    switch (type) {
      case 'privasi':
        title = S.privacyTitle;
        body = S.privacyBody;
        break;
      case 'pengembangan':
        title = S.devTitle;
        body = S.devBody;
        break;
      default:
        title = S.aboutTitle;
        body = S.aboutBody;
    }
    return Scaffold(
      backgroundColor: const Color(0xFF4C1D95),
      body: SafeArea(child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(onTap: ()=>Navigator.pop(context), child: Container(width: 40, height: 40, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.arrow_back, color: Color(0xFF1F1B2E)))),
          const SizedBox(height: 28),
          const Center(child: Text('DOKA', style: TextStyle(color: Colors.white, fontSize: 42, fontWeight: FontWeight.w900, letterSpacing: 2))),
          const SizedBox(height: 24),
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, height: 1.3)),
          const SizedBox(height: 16),
          Expanded(child: SingleChildScrollView(child: Text(body, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.7)))),
        ]),
      )),
    );
  }
}

class WalletsManagePage extends StatefulWidget {
  final FinanceController finance;
  const WalletsManagePage({super.key, required this.finance});
  @override
  State<WalletsManagePage> createState() => _WalletsManagePageState();
}

class _WalletsManagePageState extends State<WalletsManagePage> {
  @override
  Widget build(BuildContext context) {
    final f = widget.finance;
    return AnimatedBuilder(
      animation: f,
      builder: (context, _) {
        final wallets = f.wallets;
        return Scaffold(
          backgroundColor: const Color(0xFFF4F4F6),
          body: Column(children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 10, 16, 20),
              decoration: const BoxDecoration(color: Color(0xFF5B21B6), borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [_SettingsScreenState._circleBack(context), const SizedBox(width: 12), Expanded(child: Text(S.emoneyData, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))), const Icon(Icons.contactless, color: Colors.white70, size: 22)]),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(S.totalWallets, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text('${wallets.length}', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: wallets.isEmpty
                  ? Center(child: Text(S.noWallets, style: const TextStyle(color: Color(0xFF6B7280))))
                  : ListView.builder(
                      padding: const EdgeInsets.all(20),
                      itemCount: wallets.length,
                      itemBuilder: (context, i) {
                        final w = wallets[i];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                          child: Row(children: [
                            Container(width: 42, height: 42, decoration: BoxDecoration(color: const Color(0xFFEDE9FE), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF5B21B6))),
                            const SizedBox(width: 12),
                            Expanded(child: Text(w.name, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E)))),
                            IconButton(onPressed: () => _editWallet(w), icon: const Icon(Icons.edit_outlined, color: Color(0xFF5B21B6))),
                            IconButton(onPressed: () => _deleteWallet(w), icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626))),
                          ]),
                        );
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }

  Future<void> _addWallet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0');
    String type = 'ewallet';
    String colorKey = 'bni';
    final res = await showDialog<bool>(context: context, builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setS) {
        return AlertDialog(
          title: Text(S.addWallet),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: S.walletName, hintText: S.langCode == 'en' ? 'Example: wondr, BCA, GoPay' : 'Contoh: wondr, BCA, GoPay')),
            const SizedBox(height: 10),
            TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: S.balance)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(value: type, decoration: InputDecoration(labelText: S.walletType), items: [
              DropdownMenuItem(value: 'emoney', child: Text(S.emoney)),
              DropdownMenuItem(value: 'bank', child: Text(S.bank)),
              DropdownMenuItem(value: 'cash', child: Text(S.cash)),
            ], onChanged: (v) => setS(() => type = v ?? type)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(value: colorKey, decoration: InputDecoration(labelText: S.langCode == 'en' ? 'Brand/Color' : 'Brand/Warna'), items: [
              const DropdownMenuItem(value: 'bni', child: Text('wondr/BNI')),
              const DropdownMenuItem(value: 'bca', child: Text('BCA')),
              const DropdownMenuItem(value: 'shopee', child: Text('ShopeePay')),
              const DropdownMenuItem(value: 'gopay', child: Text('gopay')),
              const DropdownMenuItem(value: 'bri', child: Text('BRImo')),
              const DropdownMenuItem(value: 'dana', child: Text('DANA')),
              const DropdownMenuItem(value: 'ovo', child: Text('OVO')),
              const DropdownMenuItem(value: 'mandiri', child: Text('Mandiri')),
              DropdownMenuItem(value: 'purple', child: Text(S.otherCategory)),
            ], onChanged: (v) => setS(() => colorKey = v ?? colorKey)),
          ])),
          actions: [
            TextButton(onPressed: ()=>Navigator.pop(ctx, false), child: Text(S.cancel)),
            ElevatedButton(onPressed: ()=>Navigator.pop(ctx, true), child: Text(S.save)),
          ],
        );
      });
    });
    if (res != true) return;
    final name = nameCtrl.text.trim();
    final bal = int.tryParse(balCtrl.text.replaceAll(RegExp(r'[^0-9-]'), '')) ?? 0;
    if (name.isEmpty) return;
    await widget.finance.addWallet(name: name, type: type, balance: bal, colorKey: colorKey);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.walletUpdated)));
  }

  Future<void> _editWallet(Wallet w) async {
    final nameCtrl = TextEditingController(text: w.name);
    final balCtrl = TextEditingController(text: w.balance.toString());
    String type = w.type;
    final res = await showDialog<bool>(context: context, builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setS) {
        return AlertDialog(
          title: Text(S.edit),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: S.walletName)),
            const SizedBox(height: 10),
            TextField(controller: balCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: S.balance)),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(value: type, decoration: InputDecoration(labelText: S.walletType), items: [
              DropdownMenuItem(value: 'emoney', child: Text(S.emoney)),
              DropdownMenuItem(value: 'bank', child: Text(S.bank)),
              DropdownMenuItem(value: 'cash', child: Text(S.cash)),
            ], onChanged: (v) => setS(() => type = v ?? type)),
          ])),
          actions: [
            TextButton(onPressed: ()=>Navigator.pop(ctx, false), child: Text(S.cancel)),
            ElevatedButton(onPressed: ()=>Navigator.pop(ctx, true), child: Text(S.save)),
          ],
        );
      });
    });
    if (res != true) return;
    final name = nameCtrl.text.trim();
    final bal = int.tryParse(balCtrl.text.replaceAll(RegExp(r'[^0-9-]'), '')) ?? w.balance;
    if (name.isEmpty) return;
    await widget.finance.updateWallet(id: w.id, name: name, type: type, balance: bal, colorKey: w.colorKey);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.walletUpdated)));
  }

  Future<void> _deleteWallet(Wallet w) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(S.delete),
      content: Text(S.confirmDeleteWallet),
      actions: [
        TextButton(onPressed: ()=>Navigator.pop(ctx, false), child: Text(S.cancel)),
        ElevatedButton(onPressed: ()=>Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)), child: Text(S.delete, style: const TextStyle(color: Colors.white))),
      ],
    ));
    if (ok != true) return;
    await widget.finance.deleteWallet(w.id);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.walletDeleted)));
  }
}

String _fmtRp(int amount) {
  final neg = amount < 0;
  final s = amount.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    final posFromEnd = s.length - i;
    buf.write(s[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
  }
  final prefix = neg ? '-Rp ' : 'Rp ';
  return prefix + buf.toString();
}

String _fmtDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  final m = months[(d.month - 1).clamp(0, 11)];
  return d.day.toString() + ' ' + m + ' ' + d.year.toString();
}
