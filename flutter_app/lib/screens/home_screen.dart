import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../i18n/strings.dart';
import '../state/app_controller.dart';
import '../state/finance_controller.dart';
import 'add_transaction_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppController controller;
  final FinanceController finance;
  const HomeScreen({super.key, required this.controller, required this.finance});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  DateTime? _pausedAt;
  bool _expandedWallets = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Sembunyikan status bar atas (jam, sinyal/wifi, baterai) di tampilan utama.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: [SystemUiOverlay.bottom]);
    widget.finance.load();
    // Default ke tab Beranda (index 1) sesuai desain.
    if (widget.finance.tabIndex == 0) {
      // keep as-is; we'll map indices below
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt = DateTime.now();
    }
    if (state == AppLifecycleState.resumed && _pausedAt != null) {
      final diff = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (diff >= const Duration(minutes: 2)) {
        widget.controller.lockApp();
      }
    }
  }

  String _formatRupiah(int amount) {
    final neg = amount < 0;
    final s = amount.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return '${neg ? '-' : ''}Rp ${buf.toString()}';
  }

  String _masked() => 'Rp *********';

  String _formatShortDate(DateTime d) {
    const months = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  String _formatNumber(int amount) {
    final s = amount.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final posFromEnd = s.length - i;
      buf.write(s[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final f = widget.finance;
    return AnimatedBuilder(
      animation: Listenable.merge([c, f]),
      builder: (context, _) {
        final user = c.state.user;
        final name = user?.fullName ?? 'Pengguna';
        final initials = _initials(name);
        // 0: Insight, 1: Beranda, 2: Riwayat
        final tabIndex = f.tabIndex.clamp(0, 2);

        return Scaffold(
          backgroundColor: const Color(0xFFF6F5F8),
          body: SafeArea(
            child: Column(
              children: [
                _TopHeader(
                  name: name,
                  initials: initials,
                  total: f.totalBalance,
                  hidden: f.hiddenBalance,
                  format: _formatRupiah,
                  onToggleEye: f.toggleBalanceVisibility,
                  onSettings: () => _showSettings(context),
                  onQuickAction: () => _showAddTxn(context),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                    child: Column(
                      children: [
                        _TabsBar(
                          tabs: [S.insight, S.home, S.historyTab],
                          active: tabIndex,
                          onChanged: f.setTab,
                        ),
                        const SizedBox(height: 18),
                        if (tabIndex == 0) _InsightTab(finance: f, format: _formatRupiah),
                        if (tabIndex == 1) _HomeWalletsTab(
                          finance: f,
                          format: _formatRupiah,
                          masked: _masked,
                          expanded: _expandedWallets,
                          onToggleExpanded: () => setState(() => _expandedWallets = !_expandedWallets),
                          onAddWallet: () => _showAddWallet(context),
                        ),
                        if (tabIndex == 2) _HistoryTab(
                          finance: f,
                          format: _formatRupiah,
                          formatDate: _formatShortDate,
                          onAdd: () => _showAddTxn(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  Future<void> _showSettings(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(controller: widget.controller, finance: widget.finance),
      ),
    );
    // Saat kembali ke tampilan utama, selalu ke tab Beranda.
    widget.finance.setTab(1);
  }

  void _showAddWallet(BuildContext context) {
    final nameCtrl = TextEditingController();
    final balanceCtrl = TextEditingController();
    String type = 'ewallet';
    String colorKey = 'purple';
    String? error;
    final colorOptions = {
      'bni': const Color(0xFFF15A23),
      'bca': const Color(0xFF0060AF),
      'shopee': const Color(0xFFEE4D2D),
      'gopay': const Color(0xFF00AED6),
      'bri': const Color(0xFF00529C),
      'dana': const Color(0xFF118EEA),
      'ovo': const Color(0xFF4C2A86),
      'purple': const Color(0xFF6D28D9),
    };

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setModal) {
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(S.addWallet, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E))),
                  const SizedBox(height: 14),
                  _input(nameCtrl, S.walletName),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: _dec(S.walletType),
                    items: [
                      DropdownMenuItem(value: 'bank', child: Text(S.bank)),
                      DropdownMenuItem(value: 'ewallet', child: Text(S.emoney)),
                      DropdownMenuItem(value: 'cash', child: Text(S.cash)),
                      DropdownMenuItem(value: 'other', child: Text(S.otherCategory)),
                    ],
                    onChanged: (v) => setModal(() => type = v ?? 'ewallet'),
                  ),
                  const SizedBox(height: 10),
                  _input(balanceCtrl, S.balance, keyboard: TextInputType.number, formatMoney: true),
                  const SizedBox(height: 10),
                  Text(S.langCode == 'en' ? 'Color' : 'Warna', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF5B5670))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10, runSpacing: 10,
                    children: colorOptions.entries.map((e) {
                      final selected = colorKey == e.key;
                      return GestureDetector(
                        onTap: () => setModal(() => colorKey = e.key),
                        child: Container(
                          width: 34, height: 34,
                          decoration: BoxDecoration(
                            color: e.value, shape: BoxShape.circle,
                            border: Border.all(color: selected ? const Color(0xFF1F1B2E) : Colors.transparent, width: 2),
                          ),
                          child: selected ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                        ),
                      );
                    }).toList(),
                  ),
                  if (error != null) ...[const SizedBox(height: 10), Text(error!, style: const TextStyle(color: Color(0xFFE11D48), fontSize: 12, fontWeight: FontWeight.w600))],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity, height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF6D28D9), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) { setModal(() => error = S.noWalletName); return; }
                        final bal = int.tryParse(balanceCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0;
                        final result = await widget.finance.addWallet(name: name, type: type, balance: bal, colorKey: colorKey);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.message)));
                      },
                      child: Text(S.save, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  void _showAddChooser(BuildContext context) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined, color: Color(0xFF5B21B6)),
              title: Text(S.addTransaction, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(S.addTxnSubtitle),
              onTap: () { Navigator.pop(ctx); _showAddTxn(context); },
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF5B21B6)),
              title: Text(S.addWallet, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(S.addWalletSubtitle),
              onTap: () { Navigator.pop(ctx); _showAddWallet(context); },
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _showAddTxn(BuildContext context) async {
    final msg = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => AddTransactionScreen(finance: widget.finance)),
    );
    if (msg != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }
  static Widget _kindChip(String label, String value, String active, ValueChanged<String> onTap) {
    final selected = value == active;
    final color = value == 'income' ? const Color(0xFF059669) : const Color(0xFFE11D48);
    return Expanded(
      child: GestureDetector(
        onTap: () => onTap(value),
        child: Container(
          height: 42, alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.10) : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : const Color(0xFFE5E7EB)),
          ),
          child: Text(label, style: TextStyle(color: selected ? color : const Color(0xFF6B7280), fontWeight: FontWeight.w700, fontSize: 13)),
        ),
      ),
    );
  }

  static InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: const Color(0xFFF8F7FC),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6D28D9), width: 1.5)),
      );

  static Widget _input(TextEditingController c, String hint, {TextInputType? keyboard, bool formatMoney = false}) {
    return TextField(
      controller: c,
      keyboardType: keyboard,
      inputFormatters: formatMoney ? [FilteringTextInputFormatter.digitsOnly, _ThousandsFormatter()] : null,
      decoration: _dec(hint),
    );
  }
}

class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      buf.write(digits[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    final formatted = buf.toString();
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: formatted.length));
  }
}

class _TopHeader extends StatelessWidget {
  final String name;
  final String initials;
  final int total;
  final bool hidden;
  final String Function(int) format;
  final VoidCallback onToggleEye;
  final VoidCallback onSettings;
  final VoidCallback onQuickAction;
  const _TopHeader({required this.name, required this.initials, required this.total, required this.hidden, required this.format, required this.onToggleEye, required this.onSettings, required this.onQuickAction});

  static String _shortName(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'User';
    if (parts.length == 1) return parts.first;
    // nama depan + kata kedua (dipotong jika panjang) agar tetap pendek
    final first = parts[0];
    final second = parts[1];
    final shortSecond = second.length > 5 ? second.substring(0, 4) : second;
    final combined = '$first $shortSecond';
    return combined.length > 16 ? first : combined;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFF6D28D9), Color(0xFF7C3AED)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Row(children: [
            CircleAvatar(radius: 18, backgroundColor: Colors.white24, backgroundImage: null, child: Text(initials, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12))),
            const SizedBox(width: 10),
            Expanded(child: Text('Hi, ${_shortName(name)}', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
            IconButton(onPressed: onSettings, icon: const Icon(Icons.settings_outlined, color: Colors.white), tooltip: S.settingsTitle),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(S.total, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500)),
                  const SizedBox(width: 8),
                  InkWell(onTap: onToggleEye, borderRadius: BorderRadius.circular(20), child: Padding(padding: const EdgeInsets.all(4), child: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: Colors.white, size: 18))),
                ]),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(hidden ? 'Rp*************' : format(total), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.1))),
                const SizedBox(height: 4),
                Text(S.effectiveBalance, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4, bottom: 2),
              child: Image.asset('assets/logos/logo doka.png', height: 40, fit: BoxFit.contain),
            ),
          ]),
          const SizedBox(height: 16),
          Center(
            child: SizedBox(
              height: 40,
              child: ElevatedButton(
                onPressed: onQuickAction,
                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF6D28D9), elevation: 0, padding: const EdgeInsets.symmetric(horizontal: 28), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
                child: Text(S.add, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabsBar extends StatelessWidget {
  final List<String> tabs;
  final int active;
  final ValueChanged<int> onChanged;
  const _TabsBar({required this.tabs, required this.active, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 2))]),
      child: Row(children: List.generate(tabs.length, (i) {
        final selected = i == active;
        return Expanded(
          child: GestureDetector(
            onTap: () => onChanged(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: selected ? const Color(0xFF5B21B6) : Colors.transparent, borderRadius: BorderRadius.circular(999)),
              alignment: Alignment.center,
              child: Text(tabs[i], style: TextStyle(color: selected ? Colors.white : const Color(0xFF6B7280), fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ),
        );
      })),
    );
  }
}

class _HomeWalletsTab extends StatelessWidget {
  final FinanceController finance;
  final String Function(int) format;
  final String Function() masked;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final VoidCallback onAddWallet;
  const _HomeWalletsTab({required this.finance, required this.format, required this.masked, required this.expanded, required this.onToggleExpanded, required this.onAddWallet});

  Color _color(String key, String name) {
    final n = name.toLowerCase();
    if (key == 'bca' || n.contains('bca')) return const Color(0xFF0B4EA2); // Biru Tua
    if (key == 'bni' || n.contains('wondr') || n.contains('bni')) return const Color(0xFFF15A23); // Oranye Cerah (wondr)
    if (key == 'shopee' || n.contains('shopee')) return const Color(0xFFEE4D2D); // Merah Jingga
    if (key == 'gopay' || n.contains('gopay')) return const Color(0xFF00AEEF); // Biru Muda / Cyan
    if (key == 'bri' || n.contains('bri') || n.contains('brimo')) return const Color(0xFF003A70); // Biru Gelap (BRImo)
    if (key == 'dana' || n.contains('dana')) return const Color(0xFF118EEA); // Biru Cerah
    if (key == 'ovo' || n.contains('ovo')) return const Color(0xFF4C2A86); // Ungu Tua
    if (key == 'mandiri' || n.contains('mandiri')) return const Color(0xFF003D79);
    return const Color(0xFF6D28D9);
  }

  String _brand(String name, String key) {
    final n = name.toLowerCase();
    if (key == 'bca' || n.contains('bca')) return 'BCA';
    if (key == 'bni' || n.contains('wondr') || n.contains('bni')) return 'wondr';
    if (key == 'gopay' || n.contains('gopay')) return 'gopay';
    if (key == 'shopee' || n.contains('shopee')) return 'ShopeePay';
    if (key == 'bri' || n.contains('brimo') || n.contains('bri')) return 'BRImo';
    if (key == 'dana' || n.contains('dana')) return 'DANA';
    if (key == 'ovo' || n.contains('ovo')) return 'OVO';
    if (key == 'mandiri' || n.contains('mandiri')) return 'mandiri';
    return name;
  }

  Widget _brandLogo(String brand, String name) {
    final n = name.toLowerCase();
    String? asset;
    if (brand == 'wondr' || n.contains('wondr') || n.contains('bni')) asset = 'assets/logos/wondr.png';
    else if (brand == 'BCA' || n.contains('bca')) asset = 'assets/logos/bca.png';
    else if (brand == 'ShopeePay' || n.contains('shopee')) asset = 'assets/logos/shopeepay.png';
    else if (brand == 'gopay' || n.contains('gopay')) asset = 'assets/logos/gopay.png';
    else if (brand == 'BRImo' || n.contains('brimo') || n.contains('bri')) asset = 'assets/logos/brimo.png';
    else if (brand == 'DANA' || n.contains('dana')) asset = 'assets/logos/dana.png';
    else if (brand == 'OVO' || n.contains('ovo')) asset = 'assets/logos/ovo-e.png';

    if (asset != null) {
      final isGopay = brand == 'gopay' || n.contains('gopay');
      return Image.asset(
        asset,
        height: isGopay ? 30 : 22,
        fit: BoxFit.contain,
        alignment: Alignment.centerRight,
        errorBuilder: (_, __, ___) => Text(brand, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
      );
    }
    return Text(brand, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15), overflow: TextOverflow.ellipsis);
  }

  @override
  Widget build(BuildContext context) {
    final wallets = finance.wallets;
    final visible = expanded ? wallets : wallets.take(6).toList();
    final hasMore = wallets.length > 6;

    return Column(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(S.wallet, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF374151))),
      ),
      const SizedBox(height: 14),
      if (wallets.isEmpty)
        Container(
          width: double.infinity, padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF6D28D9), size: 36),
            const SizedBox(height: 10),
            Text(S.noWalletName, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(S.addFirstWallet, style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onAddWallet, child: Text(S.addWallet)),
          ]),
        )
      else
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visible.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 1.45,
          ),
          itemBuilder: (context, i) {
            final w = visible[i];
            final color = _color(w.colorKey, w.name);
            final brand = _brand(w.name, w.colorKey);
            return Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.10), blurRadius: 8, offset: const Offset(0, 4)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Zona kanan atas: identitas layanan / logo monokrom putih
                  Align(alignment: Alignment.topRight, child: FittedBox(fit: BoxFit.scaleDown, child: _brandLogo(brand, w.name))),
                  const Spacer(),
                  // Zona kiri tengah: label keterangan
                  Text(
                    S.effectiveBalance,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontStyle: FontStyle.italic, fontWeight: FontWeight.w400),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  // Zona kiri bawah: nominal utama (focal point)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      finance.hiddenBalance ? 'Rp *********' : format(w.balance),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18, height: 1.1),
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      if (hasMore) ...[
        const SizedBox(height: 14),
        GestureDetector(
          onTap: onToggleExpanded,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2))]),
            child: Text(expanded ? (S.langCode == 'en' ? '- Less' : '- Tutup') : (S.langCode == 'en' ? '+ More' : '+ Lainnya'), style: const TextStyle(color: Color(0xFF6D28D9), fontWeight: FontWeight.w700, fontSize: 12)),
          ),
        ),
      ],
    ]);
  }
}

class _InsightTab extends StatefulWidget {
  final FinanceController finance;
  final String Function(int) format;
  const _InsightTab({required this.finance, required this.format});
  @override
  State<_InsightTab> createState() => _InsightTabState();
}

class _InsightTabState extends State<_InsightTab> {
  bool showIncome = true;
  String walletFilter = 'all';

  String _rp(int v) => widget.format(v);
  String _masked(int v) => _rp(v);
  String _formatNum(int v) { final d = v.toString(); final b = StringBuffer(); for (int i=0;i<d.length;i++){ final p=d.length-i; b.write(d[i]); if(p>1&&p%3==1) b.write('.'); } return b.toString(); }

  @override
  Widget build(BuildContext context) {
    final f = widget.finance;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final end = DateTime(now.year, now.month + 1, 0);
    final txns = f.txns.where((t) => !t.date.isBefore(start) && !t.date.isAfter(end.add(const Duration(days: 1)))).where((t) => walletFilter == 'all' || t.walletId == walletFilter).toList();
    final incomeTotal = txns.where((t) => t.kind == 'income').fold<int>(0, (s, t) => s + t.amount);
    final expenseTotal = txns.where((t) => t.kind == 'expense').fold<int>(0, (s, t) => s + t.amount);
    final maxVal = [incomeTotal, expenseTotal, 1].reduce((a, b) => a > b ? a : b);
    final budget = f.monthlyBudget;
    final spentMonth = f.spentInCurrentBudgetPeriod(now);
    final budgetProgress = budget <= 0 ? 0.0 : (spentMonth / budget).clamp(0.0, 1.0);

    final categories = _categoryBreakdown(txns, showIncome ? 'income' : 'expense');
    final totalForMode = showIncome ? incomeTotal : expenseTotal;

    final warnings = <_Warn>[];
    final s = f.savings;
    if (f.notifEnabled) {
      if (budget > 0 && spentMonth >= budget) {
        warnings.add(_Warn(S.budgetOut, const Color(0xFFEF4444), Icons.warning_amber_rounded));
      } else if (budget > 0 && budgetProgress >= 0.8) {
        warnings.add(_Warn('${S.budgetAlmostOut} (${(budgetProgress * 100).toStringAsFixed(0)}%).', const Color(0xFFF59E0B), Icons.warning_amber_rounded));
      }
      if (s.periodTarget > 0 && s.periodSaved < s.periodTarget) {
        warnings.add(_Warn(S.savingsNotReachedNotif, const Color(0xFFF59E0B), Icons.savings_outlined));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ...warnings.map((w) => _warnBanner(w)),
      _highlight(f, budget, spentMonth, budgetProgress),
      const SizedBox(height: 18),
      _rekapHeader(start, end),
      const SizedBox(height: 10),
      _rekapCard(f, incomeTotal, expenseTotal, maxVal, totalForMode, categories, showIncome),
    ]);
  }

  Widget _warnBanner(_Warn w) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: w.color.withOpacity(0.10), borderRadius: BorderRadius.circular(12), border: Border.all(color: w.color.withOpacity(0.35))),
      child: Row(children: [Icon(w.icon, color: w.color, size: 20), const SizedBox(width: 10), Expanded(child: Text(w.text, style: TextStyle(color: w.color, fontSize: 12, fontWeight: FontWeight.w700))) ]),
    );
  }

  Widget _highlight(FinanceController f, int budget, int spentMonth, double budgetProgress) {
    final s = f.savings;
    final hasPlan = s.target > 0;
    final completed = hasPlan && s.saved >= s.target;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(S.langCode == 'en' ? 'Highlight' : 'Highlight', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF374151)))),
      GestureDetector(
        onTap: () async {
          if (!hasPlan) {
            if (f.savings.completedPlans.isNotEmpty) { _openSavingsHistory(context); return; }
            _openSavings(context); return;
          }
          if (completed) {
            final en = S.langCode == 'en';
            await showDialog<void>(context: context, builder: (d) => AlertDialog(
              title: Text(en ? 'Congratulations!' : 'Selamat!'),
              content: Text(en
                  ? 'Your savings goal has been reached. This plan will be moved to history and reset.'
                  : 'Target tabunganmu sudah tercapai. Rencana ini akan dipindahkan ke riwayat lalu direset.'),
              actions: [ElevatedButton(onPressed: () => Navigator.pop(d), child: Text('OK'))],
            ));
            await f.completeSavingsPlan();
            if (mounted) setState(() {});
            return;
          }
          _openSavingsDetail(context);
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF6D28D9), borderRadius: BorderRadius.circular(18)),
          child: hasPlan ? (completed ? _savingsCompletedCard(s) : _savingsPlanCard(s)) : _savingsEmptyCard(hasHistory: f.savings.completedPlans.isNotEmpty),
        ),
      ),
      const SizedBox(height: 12),
      GestureDetector(
        onTap: () => _openBudget(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF51607A), borderRadius: BorderRadius.circular(18)),
          child: budget > 0
              ? (spentMonth >= budget
                  ? _budgetWarningCard(spentMonth, budget)
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(S.monthlyBudget, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))),
                        Text('${(budgetProgress * 100).toStringAsFixed(0)}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                      const SizedBox(height: 10),
                      ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: budgetProgress, minHeight: 10, backgroundColor: Colors.white24, valueColor: AlwaysStoppedAnimation(_progressColor(budgetProgress)))),
                      const SizedBox(height: 10),
                      Text('${_masked(spentMonth)} / ${_masked(budget)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    ]))
              : _budgetEmptyCard(),
        ),
      ),
    ]);
  }

  Widget _savingsEmptyCard({bool hasHistory = false}) {
    final en = S.langCode == 'en';
    return Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(S.startSaving, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(S.startSaving == 'Ayo mulai menabung' ? 'Mulai menabung dengan mengatur saldo yang ingin anda sisihkan' : 'Start saving by setting aside the amount you want to save', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
        if (hasHistory) ...[
          const SizedBox(height: 8),
          Text(en ? 'Tap to view completed plan history.' : 'Ketuk untuk lihat riwayat rencana tabungan yang tercapai.', style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ])),
      const SizedBox(width: 10),
      const Icon(Icons.monetization_on_outlined, color: Colors.white, size: 64),
    ]);
  }

  Widget _budgetWarningCard(int spentMonth, int budget) {
    final en = S.langCode == 'en';
    return Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFEF4444), borderRadius: BorderRadius.circular(999)), child: Text(en ? 'Warning' : 'Peringatan', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700))),
        const SizedBox(height: 10),
        Text(en ? 'Budget limit reached!' : 'Anggaranmu sudah habis!', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(en ? 'You have used 100% of your monthly budget. Be careful with your spending this period.' : 'Kamu sudah memakai 100% anggaran bulan ini. Hati-hati ya, kendalikan pengeluaranmu di periode ini.', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
        const SizedBox(height: 8),
        Text('${_masked(spentMonth)} / ${_masked(budget)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ])),
      const SizedBox(width: 10),
      Container(width: 64, height: 64, decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(18)), child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFCA5A5), size: 38)),
    ]);
  }

  Widget _budgetEmptyCard() {
    final en = S.langCode == 'en';
    return Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
          child: Text(en ? 'Not set' : 'Belum diatur', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 10),
        Text(en ? 'Set monthly budget' : 'Atur anggaran bulanan', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text(en ? 'Control your spending by setting a monthly limit.' : 'Kontrol pengeluaranmu dengan batas anggaran tiap bulan.', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
      ])),
      const SizedBox(width: 10),
      Container(
        width: 64, height: 64,
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(18)),
        child: const Icon(Icons.pie_chart_outline_rounded, color: Colors.white, size: 36),
      ),
    ]);
  }

  String _periodLabel(String p) {
    final en = S.langCode == 'en';
    switch (p) {
      case 'Harian': return en ? 'Daily' : p;
      case 'Mingguan': return en ? 'Weekly' : p;
      case 'Bulanan': return en ? 'Monthly' : p;
      case 'Tahunan': return en ? 'Yearly' : p;
      case 'Daily': return en ? p : 'Harian';
      case 'Weekly': return en ? p : 'Mingguan';
      case 'Monthly': return en ? p : 'Bulanan';
      case 'Yearly': return en ? p : 'Tahunan';
      default: return p;
    }
  }

  Color _progressColor(double p) {
    // hijau -> kuning -> merah secara bertahap
    if (p <= 0.5) {
      final t = (p / 0.5).clamp(0.0, 1.0);
      return Color.lerp(const Color(0xFF22C55E), const Color(0xFFF4C542), t)!;
    }
    final t = ((p - 0.5) / 0.5).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xFFF4C542), const Color(0xFFEF4444), t)!;
  }

  Widget _savingsCompletedCard(SavingsPlan s) {
    final en = S.langCode == 'en';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.celebration_rounded, color: Color(0xFFFDE68A), size: 26),
        const SizedBox(width: 8),
        Expanded(child: Text(en ? 'Congratulations!' : 'Selamat!', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
      ]),
      const SizedBox(height: 10),
      Text(en ? 'Your savings goal is complete.' : 'Target tabunganmu sudah tercapai.', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(en ? 'Tap this card to save it to history and start a new plan.' : 'Ketuk kartu ini untuk menyimpan ke riwayat dan mulai rencana baru.', style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
      const SizedBox(height: 10),
      Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(12)), child: Text('${_masked(s.saved)} ${S.langCode == 'en' ? 'of' : 'dari'} ${_masked(s.target)}', style: const TextStyle(color: Color(0xFF86EFAC), fontWeight: FontWeight.w800))),
    ]);
  }

  Widget _savingsPlanCard(SavingsPlan s) {
    final denom = s.periodTarget > 0 ? s.periodTarget : s.target;
    final numer = s.periodSaved;
    final progress = denom <= 0 ? 0.0 : (numer / denom).clamp(0.0, 1.0);
    final reached = denom > 0 && numer >= denom;
    final statusColor = reached ? const Color(0xFF22C55E) : const Color(0xFFEF4444);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(S.savingsPlan, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
        Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)), child: Text(_periodLabel(s.period), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))),
      ]),
      const SizedBox(height: 6),
      Text(_masked(s.target), style: const TextStyle(color: Color(0xFF86EFAC), fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: progress, minHeight: 10, backgroundColor: Colors.white24, valueColor: AlwaysStoppedAnimation(statusColor))),
      const SizedBox(height: 10),
      Text('${_masked(numer)} / ${_masked(denom)}', style: TextStyle(color: statusColor, fontWeight: FontWeight.w700)),
    ]);
  }

  Widget _rekapHeader(DateTime start, DateTime end) {
    String fmt(DateTime d) { const id = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des']; const en = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec']; final m = (S.langCode == 'en' ? en : id)[d.month-1]; return '${d.day} $m ${d.year}'; }
    return Row(children: [
      Expanded(child: Text(S.financialRecap, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E)))),
      Text('${fmt(start)} - ${fmt(end)}', style: const TextStyle(fontSize: 10, color: Color(0xFF6B7280))),
      const SizedBox(width: 6),
      const Icon(Icons.edit_calendar_outlined, size: 18, color: Color(0xFF374151)),
    ]);
  }

  Widget _rekapCard(FinanceController f, int incomeTotal, int expenseTotal, int maxVal, int totalForMode, List<_CatRow> categories, bool showIncomeMode) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE5E7EB))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(10)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: walletFilter,
              isDense: true,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: 'all', child: Text(S.allWallets)),
                ...f.wallets.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))),
              ],
              onChanged: (v) => setState(() => walletFilter = v ?? 'all'),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: _barBlock(S.income, incomeTotal, maxVal, const Color(0xFF22C55E))),
          const SizedBox(width: 16),
          Expanded(child: _barBlock(S.expense, expenseTotal, maxVal, const Color(0xFFEF4444))),
        ]),
        const SizedBox(height: 8),
        Center(child: Text('${S.difference} ${_masked((incomeTotal - expenseTotal).abs())}', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12))),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: const Color(0xFFF3EEFF), borderRadius: BorderRadius.circular(999)),
          child: Row(children: [
            _seg(S.income, showIncomeMode, () => setState(() => showIncome = true)),
            _seg(S.expense, !showIncomeMode, () => setState(() => showIncome = false)),
          ]),
        ),
        const SizedBox(height: 12),
        ...categories.map((c) => _catRow(c, totalForMode, showIncomeMode)),
        if (categories.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(S.noCategoryData, style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12))),
      ]),
    );
  }

  Widget _barBlock(String label, int value, int maxVal, Color color) {
    final h = 120.0 * (value / maxVal);
    return Column(children: [
      Text(_masked(value), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13)),
      const SizedBox(height: 8),
      Container(height: 130, alignment: Alignment.bottomCenter, child: Container(height: h < 6 && value > 0 ? 6 : h, width: 54, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)))),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF374151))),
    ]);
  }

  Widget _seg(String label, bool active, VoidCallback onTap) {
    return Expanded(child: GestureDetector(onTap: onTap, child: Container(padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(color: active ? const Color(0xFF5B21B6) : Colors.transparent, borderRadius: BorderRadius.circular(999)), alignment: Alignment.center, child: Text(label, style: TextStyle(color: active ? Colors.white : const Color(0xFF6B7280), fontWeight: FontWeight.w700, fontSize: 12)))));
  }

  String _catLabel(String name) {
    final en = S.langCode == 'en';
    const idToEn = {
      'Gaji': 'Salary', 'Investasi': 'Investment', 'Saldo Awal': 'Initial Balance',
      'Lainnya': 'Others', 'Tagihan': 'Bills', 'Belanja': 'Shopping', 'Makanan': 'Food',
      'Top up': 'Top up', 'Tabungan': 'Savings',
    };
    const enToId = {
      'Salary': 'Gaji', 'Investment': 'Investasi', 'Initial Balance': 'Saldo Awal',
      'Others': 'Lainnya', 'Bills': 'Tagihan', 'Shopping': 'Belanja', 'Food': 'Makanan',
      'Savings': 'Tabungan',
    };
    if (en) return idToEn[name] ?? name;
    return enToId[name] ?? name;
  }

  Widget _catRow(_CatRow c, int total, bool incomeMode) {
    final pct = total <= 0 ? 0.0 : (c.amount / total * 100);
    final color = incomeMode ? const Color(0xFF22C55E) : const Color(0xFFEF4444);
    final icon = incomeMode ? Icons.trending_up : Icons.trending_down;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Container(width: 34, height: 34, decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle), child: Icon(icon, color: color, size: 18)),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_catLabel(c.name), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E))),
          Text('${_masked(c.amount)} - ${pct.toStringAsFixed(pct % 1 == 0 ? 0 : 1)}%', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
        ])),
        const Icon(Icons.chevron_right, color: Color(0xFF9CA3AF)),
      ]),
    );
  }

  List<_CatRow> _categoryBreakdown(List<dynamic> txns, String kind) {
    final map = <String, int>{};
    for (final t in txns) {
      if (t.kind != kind) continue;
      final name = t.category as String;
      final amount = t.amount as int;
      map[name] = (map[name] ?? 0) + amount;
    }
    final list = map.entries.map((e) => _CatRow(e.key, e.value)).toList()..sort((a,b)=>b.amount.compareTo(a.amount));
    return list;
  }

  Future<void> _openBudget(BuildContext context) async {
    final ctrl = TextEditingController(text: _formatNum(widget.finance.monthlyBudget));
    await showDialog(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) {
        return Dialog(
          backgroundColor: const Color(0xFF5B21B6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [Expanded(child: Text(S.setBudget, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20))), const Icon(Icons.show_chart, color: Color(0xFF86EFAC))]),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: const Color(0xFF3B1D6A), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Text('Rp', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: ctrl, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, _ThousandsFormatter()], style: const TextStyle(color: Colors.white), decoration: InputDecoration(border: InputBorder.none, hintText: S.nominal, hintStyle: const TextStyle(color: Colors.white54)))),
                  IconButton(onPressed: ctrl.clear, icon: const Icon(Icons.close, color: Colors.white)),
                ]),
              ),
              const SizedBox(height: 18),
              SizedBox(width: double.infinity, height: 46, child: ElevatedButton(onPressed: () async { final v = int.tryParse(ctrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0; await widget.finance.setMonthlyBudget(v); if (ctx.mounted) Navigator.pop(ctx); }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))), child: Text(S.save, style: const TextStyle(fontWeight: FontWeight.w700)))),
            ]),
          ),
        );
      },
    );
    setState(() {});
  }

  Future<void> _openSavings(BuildContext context) async {
    final s = widget.finance.savings;
    final targetCtrl = TextEditingController(text: s.target > 0 ? _formatNum(s.target) : '');
    final periodTargetCtrl = TextEditingController(text: s.periodTarget > 0 ? _formatNum(s.periodTarget) : '');
    final savedCtrl = TextEditingController(text: s.saved > 0 ? _formatNum(s.saved) : '');
    String period = s.period;
    String? walletId = s.walletId ?? (widget.finance.wallets.isNotEmpty ? widget.finance.wallets.first.id : null);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF3F3F4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setM) {
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF5B21B6), borderRadius: BorderRadius.circular(999)), child: Text(S.startSaving, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
              const SizedBox(height: 16),
              _label(S.savingsTarget),
              _moneyField(targetCtrl),
              const SizedBox(height: 12),
              _label(S.period),
              Wrap(spacing: 8, children: [S.monthly,S.weekly,S.daily].map((p) => ChoiceChip(label: Text(p), selected: period == p, onSelected: (_) => setM(() => period = p))).toList()),
              const SizedBox(height: 12),
              _label('${S.periodTarget} (${_periodLabel(period)})'),
              _moneyField(periodTargetCtrl),
              const SizedBox(height: 12),
              _label(S.savedAmount),
              _moneyField(savedCtrl),
              const SizedBox(height: 12),
              _label(S.wallet),
              Wrap(spacing: 8, runSpacing: 8, children: widget.finance.wallets.map((w) => ChoiceChip(label: Text(w.name), selected: walletId == w.id, onSelected: (_) => setM(() => walletId = w.id))).toList()),
              const SizedBox(height: 18),
              SizedBox(width: double.infinity, height: 48, child: ElevatedButton(onPressed: () async { final target = int.tryParse(targetCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0; final periodTarget = int.tryParse(periodTargetCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0; final saved = int.tryParse(savedCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0; await widget.finance.setSavingsPlan(target: target, period: period, saved: saved, periodTarget: periodTarget, periodSaved: saved, walletId: walletId); if (ctx.mounted) Navigator.pop(ctx); }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4C1D95), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))), child: Text(S.save, style: const TextStyle(fontWeight: FontWeight.w700)))),
            ])),
          );
        });
      },
    );
    setState(() {});
  }

  Future<void> _openSavingsHistory(BuildContext context) async {
    final f = widget.finance;
    final s = f.savings;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF3F3F4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF5B21B6), borderRadius: BorderRadius.circular(999)), child: Text(S.savings, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
            const SizedBox(height: 16),
            Text(S.langCode == 'en' ? 'Previous savings plans' : 'Riwayat rencana tabungan sebelumnya', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E))),
            const SizedBox(height: 8),
            if (s.completedPlans.isEmpty)
              Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)), child: Text(S.langCode == 'en' ? 'No completed savings plans yet.' : 'Belum ada rencana tabungan yang tercapai.', style: const TextStyle(color: Color(0xFF6B7280))))
            else
              ...s.completedPlans.reversed.map((cp) {
                final done = '${cp.completedAt.day.toString().padLeft(2, '0')}/${cp.completedAt.month.toString().padLeft(2, '0')}/${cp.completedAt.year}';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    const Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${S.savingsTarget} ${_rp(cp.target)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E))),
                      const SizedBox(height: 2),
                      Text('${S.langCode == 'en' ? 'Reached' : 'Tercapai'} $done - ${_periodLabel(cp.period)}', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                    ])),
                    Text(_rp(cp.saved), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                  ]),
                );
              }),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, height: 46, child: ElevatedButton(
              onPressed: () { Navigator.pop(ctx); _openSavings(context); },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF5B21B6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(S.langCode == 'en' ? 'Create New Plan' : 'Buat Rencana Baru', style: const TextStyle(fontWeight: FontWeight.w700)),
            )),
          ])),
        );
      },
    );
  }

  Future<void> _openSavingsDetail(BuildContext context) async {
    final f = widget.finance;
    final s = f.savings;
    String fmtDate(DateTime d) => '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
    String periodKey(DateTime d) {
      final p = s.period;
      if (p == 'Harian' || p == 'Daily') return fmtDate(d);
      if (p == 'Mingguan' || p == 'Weekly') {
        // start of week (Monday)
        final start = d.subtract(Duration(days: d.weekday - 1));
        final end = start.add(const Duration(days: 6));
        return '${fmtDate(start)} - ${fmtDate(end)}';
      }
      // Bulanan/Monthly
      const id = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'];
      const en = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
      final m = (S.langCode == 'en' ? en : id)[d.month - 1];
      return '$m ${d.year}';
    }

    final entries = [...s.history]..sort((a,b)=>b.date.compareTo(a.date));
    final grouped = <String, int>{};
    final order = <String>[];
    for (final e in entries) {
      final k = periodKey(e.date);
      if (!grouped.containsKey(k)) { grouped[k] = 0; order.add(k); }
      grouped[k] = (grouped[k] ?? 0) + e.amount;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF3F3F4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF5B21B6), borderRadius: BorderRadius.circular(999)), child: Text(S.savings, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
            const SizedBox(height: 16),
            Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(S.langCode == 'en' ? 'Total savings collected' : 'Total tabungan terkumpul', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
              const SizedBox(height: 6),
              Text(_rp(s.saved), style: const TextStyle(color: Color(0xFF2D1B4E), fontSize: 24, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('${S.savingsTarget}: ${_rp(s.target)}', style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
            ])),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: Text(S.langCode == 'en' ? 'Savings history (${_periodLabel(s.period)})' : 'Riwayat tabungan (${_periodLabel(s.period)})', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E)))),
              TextButton(onPressed: () { Navigator.pop(ctx); _openSavings(context); }, child: Text(S.edit)),
            ]),
            if (s.history.isNotEmpty || s.completedPlans.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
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
                      await widget.finance.clearSavingsHistory();
                      if (ctx.mounted) Navigator.pop(ctx);
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(S.langCode == 'en' ? 'Delete savings history' : 'Hapus riwayat tabungan'),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626), padding: EdgeInsets.zero),
                ),
              ),
            const SizedBox(height: 6),
            if (order.isEmpty)
              Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)), child: Text(S.langCode == 'en' ? 'No savings history yet.' : 'Belum ada riwayat tabungan.', style: const TextStyle(color: Color(0xFF6B7280))))
            else
              ...order.map((k) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1F1B2E)))),
                  Text(_rp(grouped[k] ?? 0), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                ]),
              )),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, height: 46, child: ElevatedButton(
              onPressed: () { Navigator.pop(ctx); _openDeposit(context); },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF5B21B6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(S.addSaving, style: const TextStyle(fontWeight: FontWeight.w700)),
            )),
            if (s.completedPlans.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(S.langCode == 'en' ? 'Previous savings plans' : 'Riwayat rencana tabungan sebelumnya', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E))),
              const SizedBox(height: 8),
              ...s.completedPlans.reversed.map((cp) {
                final done = '${cp.completedAt.day.toString().padLeft(2, '0')}/${cp.completedAt.month.toString().padLeft(2, '0')}/${cp.completedAt.year}';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    const Icon(Icons.check_circle, color: Color(0xFF16A34A), size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${S.savingsTarget} ${_rp(cp.target)}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E))),
                      const SizedBox(height: 2),
                      Text('${S.langCode == 'en' ? 'Reached' : 'Tercapai'} $done - ${_periodLabel(cp.period)}', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                    ])),
                    Text(_rp(cp.saved), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                  ]),
                );
              }),
            ],
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, height: 46, child: OutlinedButton(
              onPressed: () async {
                final ok = await showDialog<bool>(context: ctx, builder: (d) => AlertDialog(
                  title: Text(S.langCode == 'en' ? 'Delete savings plan?' : 'Hapus rencana tabungan?'),
                  content: Text(S.langCode == 'en' ? 'This will remove the savings plan and its history.' : 'Rencana tabungan dan riwayatnya akan dihapus.'),
                  actions: [
                    TextButton(onPressed: ()=>Navigator.pop(d,false), child: Text(S.cancel)),
                    ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white), onPressed: ()=>Navigator.pop(d,true), child: Text(S.delete)),
                  ],
                ));
                if (ok == true) {
                  await f.clearSavingsPlan();
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626), side: const BorderSide(color: Color(0xFFDC2626)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(S.langCode == 'en' ? 'Delete Savings Plan' : 'Hapus Rencana Tabungan', style: const TextStyle(fontWeight: FontWeight.w700)),
            )),
          ])),
        );
      },
    );
  }

  Future<void> _openDeposit(BuildContext context) async {
    final ctrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(S.addSavingTitle),
          content: TextField(controller: ctrl, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, _ThousandsFormatter()], decoration: InputDecoration(prefixText: 'Rp ', hintText: S.savingAmount)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.cancel)),
            ElevatedButton(onPressed: () async { final v = int.tryParse(ctrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0; await widget.finance.addSavingsDeposit(v); if (ctx.mounted) Navigator.pop(ctx); }, child: Text(S.save)),
          ],
        );
      },
    );
    setState(() {});
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.black)));
  Widget _moneyField(TextEditingController c) => Container(padding: const EdgeInsets.symmetric(horizontal: 14), decoration: BoxDecoration(color: const Color(0xFFD9D9DE), borderRadius: BorderRadius.circular(16)), child: Row(children: [const Text('Rp', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)), const SizedBox(width: 8), Expanded(child: TextField(controller: c, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, _ThousandsFormatter()], style: const TextStyle(color: Colors.black), decoration: InputDecoration(border: InputBorder.none, hintText: S.nominal, hintStyle: const TextStyle(color: Colors.black54))))]));
}

class _CatRow { final String name; final int amount; _CatRow(this.name, this.amount); }
class _Warn { final String text; final Color color; final IconData icon; _Warn(this.text, this.color, this.icon); }

class _HistoryTab extends StatelessWidget {
  final FinanceController finance;
  final String Function(int) format;
  final String Function(DateTime) formatDate;
  final VoidCallback onAdd;
  const _HistoryTab({required this.finance, required this.format, required this.formatDate, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final txns = finance.txns;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(S.historyTab, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF1F1B2E)))),
        TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 18), label: Text(S.add)),
      ]),
      const SizedBox(height: 8),
      if (txns.isEmpty)
        Container(
          width: double.infinity, padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            const Icon(Icons.receipt_long_outlined, color: Color(0xFF6D28D9), size: 36),
            const SizedBox(height: 10),
            Text(S.noTxns, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF1F1B2E))),
            const SizedBox(height: 4),
            Text(S.tapToAddTxn, style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
          ]),
        )
      else
        ...txns.map((t) {
          final wallet = finance.walletById(t.walletId);
          final isIncome = t.kind == 'income';
          final iconColor = isIncome ? const Color(0xFF22C55E) : const Color(0xFFEF4444);
          final icon = isIncome ? Icons.trending_up : Icons.trending_down;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              onTap: () => _showAction(context, t),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(color: const Color(0xFF6D28D9), borderRadius: BorderRadius.circular(999)),
                child: Row(children: [
                  Icon(icon, color: iconColor, size: 28),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_catLabel(t.category.isNotEmpty ? t.category : t.title), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(format(t.amount), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                  ])),
                  _walletLogo(wallet),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right, color: Colors.white),
                ]),
              ),
            ),
          );
        }),
    ]);
  }

  Widget _walletLogo(dynamic wallet) {
    final name = (wallet?.name ?? '').toString();
    final key = (wallet?.colorKey ?? '').toString();
    final n = name.toLowerCase();
    String? asset;
    if (n.contains('wondr') || n.contains('bni') || key == 'bni') {
      asset = 'assets/logos/wondr.png';
    } else if (n.contains('bca') || key == 'bca') {
      asset = 'assets/logos/bca.png';
    } else if (n.contains('shopee') || key == 'shopee') {
      asset = 'assets/logos/shopeepay.png';
    } else if (n.contains('gopay') || key == 'gopay') {
      asset = 'assets/logos/gopay.png';
    } else if (n.contains('brimo') || n.contains('bri') || key == 'bri') {
      asset = 'assets/logos/brimo.png';
    } else if (n.contains('dana') || key == 'dana') {
      asset = 'assets/logos/dana.png';
    } else if (n.contains('ovo') || key == 'ovo') {
      asset = 'assets/logos/ovo-e.png';
    }
    if (asset != null) {
      final h = (n.contains('gopay') || key == 'gopay') ? 26.0 : 20.0;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 72),
        child: Image.asset(asset, height: h, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Text(name.isEmpty ? S.wallet : name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14), overflow: TextOverflow.ellipsis)),
      );
    }
    return Text(name.isEmpty ? S.wallet : name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14), overflow: TextOverflow.ellipsis);
  }

  void _showAction(BuildContext context, dynamic t) {
    final wallet = finance.walletById(t.walletId);
    showDialog(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) {
        return Dialog(
          backgroundColor: const Color(0xFF5B21B6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Icon(t.kind == 'income' ? Icons.trending_up : Icons.trending_down, color: t.kind == 'income' ? const Color(0xFF22C55E) : const Color(0xFFEF4444)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_catLabel(t.category), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  Text(format(t.amount), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ])),
                Text(wallet?.name ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: _actionBtn(S.edit, () { Navigator.pop(ctx); _showEdit(context, t); })),
                const SizedBox(width: 12),
                Expanded(child: _actionBtn(S.delete, () async {
                  final res = await finance.deleteTxn(t.id);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                })),
              ]),
            ]),
          ),
        );
      },
    );
  }

  String _fmtAmount(int v) { final d = v.toString(); final b = StringBuffer(); for (int i=0;i<d.length;i++){ final p=d.length-i; b.write(d[i]); if(p>1&&p%3==1) b.write('.'); } return b.toString(); }

  Widget _actionBtn(String label, VoidCallback onTap) {
    return SizedBox(
      height: 46,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)), elevation: 0),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    );
  }

  String _catLabel(String name) {
    final en = S.langCode == 'en';
    const idToEn = {
      'Gaji': 'Salary', 'Investasi': 'Investment', 'Saldo Awal': 'Initial Balance',
      'Lainnya': 'Others', 'Tagihan': 'Bills', 'Belanja': 'Shopping', 'Makanan': 'Food',
      'Top up': 'Top up', 'Tabungan': 'Savings',
    };
    const enToId = {
      'Salary': 'Gaji', 'Investment': 'Investasi', 'Initial Balance': 'Saldo Awal',
      'Others': 'Lainnya', 'Bills': 'Tagihan', 'Shopping': 'Belanja', 'Food': 'Makanan',
      'Savings': 'Tabungan',
    };
    if (en) return idToEn[name] ?? name;
    return enToId[name] ?? name;
  }

  void _showEdit(BuildContext context, dynamic t) {
    String kind = t.kind as String;
    String category = _catLabel(t.category as String);
    String walletId = t.walletId as String;
    final amountCtrl = TextEditingController(text: _fmtAmount((t.amount as int)));

    List<String> catsFor(String k) {
      final en = S.langCode == 'en';
      return k == 'income'
          ? [en ? 'Salary' : 'Gaji', en ? 'Investment' : 'Investasi', en ? 'Initial Balance' : 'Saldo Awal', S.otherCategory, S.savings]
          : [en ? 'Bills' : 'Tagihan', en ? 'Shopping' : 'Belanja', en ? 'Food' : 'Makanan', S.otherCategory, 'Top up'];
    }

    showDialog(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setM) {
          final wallet = finance.walletById(walletId);
          final cats = catsFor(kind);
          if (!cats.contains(category)) {
            cats.insert(0, category.isEmpty ? (kind == 'income' ? (S.langCode == 'en' ? 'Salary' : 'Gaji') : (S.langCode == 'en' ? 'Bills' : 'Tagihan')) : category);
          }
          return Dialog(
            backgroundColor: const Color(0xFF5B21B6),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [Expanded(child: Text(S.edit, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))), Text(wallet?.name ?? '', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))]),
                const SizedBox(height: 16),
                _editFieldDropdown<String>(
                  value: kind,
                  items: [DropdownMenuItem(value: 'income', child: Text(S.income)), DropdownMenuItem(value: 'expense', child: Text(S.expense))],
                  onChanged: (v) => setM(() {
                    kind = v ?? kind;
                    final next = catsFor(kind);
                    if (!next.contains(category)) category = next.first;
                  }),
                ),
                const SizedBox(height: 10),
                _editFieldDropdown<String>(
                  value: category,
                  items: cats.map((c) => DropdownMenuItem<String>(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setM(() => category = v ?? category),
                ),
                const SizedBox(height: 10),
                _editTextField(amountCtrl, S.amountLabel, prefix: 'Rp ', number: true),
                const SizedBox(height: 10),
                _editFieldDropdown<String>(
                  value: walletId,
                  items: finance.wallets.map((w) => DropdownMenuItem<String>(value: w.id, child: Text(w.name))).toList(),
                  onChanged: (v) => setM(() => walletId = v ?? walletId),
                ),
                const SizedBox(height: 18),
                SizedBox(width: double.infinity, height: 48, child: ElevatedButton(onPressed: () async {
                  final amount = int.tryParse(amountCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0;
                  final res = await finance.updateTxn(id: t.id as String, title: category, amount: amount, kind: kind, category: category, walletId: walletId, date: t.date as DateTime, note: t.note as String?);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                }, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))), child: Text(S.save, style: const TextStyle(fontWeight: FontWeight.w700)))),
              ])),
            ),
          );
        });
      },
    );
  }

  static Widget _editTextField(TextEditingController c, String hint, {String? prefix, bool number = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
      child: TextField(
        controller: c,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly, _ThousandsFormatter()] : null,
        style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w600),
        cursorColor: Color(0xFF5B21B6),
        decoration: InputDecoration(border: InputBorder.none, hintText: hint, prefixText: prefix, hintStyle: const TextStyle(color: Colors.black54), prefixStyle: const TextStyle(color: Colors.black, fontWeight: FontWeight.w600)),
      ),
    );
  }

  static Widget _editFieldDropdown<T>({required T value, required List<DropdownMenuItem<T>> items, required ValueChanged<T?> onChanged}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          items: items,
          onChanged: onChanged,
          dropdownColor: Colors.white,
          iconEnabledColor: Colors.black87,
          style: const TextStyle(color: Colors.black, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}







