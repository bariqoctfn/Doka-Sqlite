import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/finance_controller.dart';
import '../i18n/strings.dart';

class AddTransactionScreen extends StatefulWidget {
  final FinanceController finance;
  const AddTransactionScreen({super.key, required this.finance});

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  String kind = 'income'; // income | expense
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final ddCtrl = TextEditingController();
  final mmCtrl = TextEditingController();
  final yyyyCtrl = TextEditingController();
  String category = 'Gaji';
  String? walletId;
  String? error;
  String? info;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    ddCtrl.text = now.day.toString().padLeft(2, '0');
    mmCtrl.text = now.month.toString().padLeft(2, '0');
    yyyyCtrl.text = now.year.toString();
    walletId = widget.finance.wallets.isNotEmpty ? widget.finance.wallets.first.id : null;
  }

  @override
  void dispose() {
    amountCtrl.dispose(); noteCtrl.dispose(); ddCtrl.dispose(); mmCtrl.dispose(); yyyyCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get categories {
    final en = S.langCode == 'en';
    if (kind == 'income') {
      return [
        {'name': en ? 'Salary' : 'Gaji', 'icon': Icons.work_outline, 'color': const Color(0xFFF59E0B)},
        {'name': en ? 'Investment' : 'Investasi', 'icon': Icons.show_chart, 'color': const Color(0xFF5B21B6)},
        {'name': en ? 'Initial Balance' : 'Saldo Awal', 'icon': Icons.account_balance_wallet_outlined, 'color': const Color(0xFFEA580C)},
        {'name': S.otherCategory, 'icon': Icons.grid_view_rounded, 'color': const Color(0xFF38BDF8)},
      ];
    }
    return [
      {'name': en ? 'Bills' : 'Tagihan', 'icon': Icons.receipt_long_outlined, 'color': const Color(0xFFF59E0B)},
      {'name': en ? 'Shopping' : 'Belanja', 'icon': Icons.storefront_outlined, 'color': const Color(0xFF5B21B6)},
      {'name': en ? 'Food' : 'Makanan', 'icon': Icons.restaurant_outlined, 'color': const Color(0xFFEA580C)},
      {'name': S.otherCategory, 'icon': Icons.grid_view_rounded, 'color': const Color(0xFF38BDF8)},
    ];
  }

  String _formatNumber(String digits) {
    final d = digits.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.isEmpty) return '';
    final buf = StringBuffer();
    for (int i = 0; i < d.length; i++) {
      final posFromEnd = d.length - i;
      buf.write(d[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write('.');
    }
    return buf.toString();
  }


  Future<void> _save() async {
    final amount = int.tryParse(amountCtrl.text.replaceAll('.', '').replaceAll(',', '')) ?? 0;
    final dd = int.tryParse(ddCtrl.text) ?? 0;
    final mm = int.tryParse(mmCtrl.text) ?? 0;
    final yyyy = int.tryParse(yyyyCtrl.text) ?? 0;
    DateTime? date;
    try { date = DateTime(yyyy, mm, dd); if (date.year != yyyy || date.month != mm || date.day != dd) date = null; } catch (_) { date = null; }
    if (amount <= 0) { setState(() => error = S.amountGtZero); return; }
    if (date == null) { setState(() => error = S.invalidDate); return; }
    if (walletId == null || walletId!.isEmpty) { setState(() => error = S.selectWallet); return; }
    setState(() { saving = true; error = null; });
    final title = noteCtrl.text.trim().isEmpty ? category : noteCtrl.text.trim();
    final result = await widget.finance.addTxn(
      title: title,
      amount: amount,
      kind: kind,
      category: category,
      walletId: walletId!,
      date: date,
      note: noteCtrl.text.trim(),
    );
    // Integrasi otomatis: kategori Tabungan menambah ke sistem tabungan.
    if (category == 'Tabungan' || category == S.savings) {
      await widget.finance.addSavingsDeposit(amount, date: date);
    }
    if (!mounted) return;
    setState(() { saving = false; });
    Navigator.pop(context, result.message);
  }

  @override
  Widget build(BuildContext context) {
    final isIncome = kind == 'income';
    return Scaffold(
      backgroundColor: const Color(0xFFF3F3F4),
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    _typeToggle(isIncome),
                    const SizedBox(height: 14),
                    _amountField(),
                    const SizedBox(height: 12),
                    _noteField(),
                    const SizedBox(height: 12),
                    _dateFields(),
                    const SizedBox(height: 16),
                    _sectionLabel(S.category),
                    const SizedBox(height: 10),
                    _categoryBox(isIncome),
                    const SizedBox(height: 16),
                    _sectionLabel(S.wallet),
                    const SizedBox(height: 10),
                    _walletBox(),
                    if (info != null) ...[const SizedBox(height: 12), Text(info!, style: const TextStyle(color: Color(0xFF5B21B6), fontSize: 12, fontWeight: FontWeight.w600))],
                    if (error != null) ...[const SizedBox(height: 12), Text(error!, style: const TextStyle(color: Color(0xFFE11D48), fontSize: 12, fontWeight: FontWeight.w600))],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity, height: 52,
                      child: ElevatedButton(
                        onPressed: saving ? null : _save,
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4C1D95), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)), elevation: 0),
                        child: Text(saving ? S.saving : S.save, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
      decoration: const BoxDecoration(
        color: Color(0xFF6D28D9),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: Row(
        children: [
          IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back, color: Colors.white), padding: EdgeInsets.zero, constraints: const BoxConstraints()),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(S.ourWallet, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(S.manageCentral, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
          const Icon(Icons.contactless_outlined, color: Colors.white, size: 28),
        ],
      ),
    );
  }


  Widget _typeToggle(bool isIncome) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: const Color(0xFF4C1D95), borderRadius: BorderRadius.circular(999)),
      child: Row(children: [
        _toggleItem(S.income, isIncome, const Color(0xFF34D399), () => setState(() { kind = 'income'; category = S.langCode == 'en' ? 'Salary' : 'Gaji'; })),
        _toggleItem(S.expense, !isIncome, const Color(0xFFE879A0), () => setState(() { kind = 'expense'; category = S.langCode == 'en' ? 'Bills' : 'Tagihan'; })),
      ]),
    );
  }

  Widget _toggleItem(String label, bool active, Color activeColor, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: active ? activeColor : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          alignment: Alignment.center,
          child: Text(label, style: TextStyle(color: active ? Colors.white : Colors.white70, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }

  Widget _amountField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: const Color(0xFFD9D9DE), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        const Text('Rp', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF374151))),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: amountCtrl,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.black),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, _Thousands()],
            decoration: InputDecoration(border: InputBorder.none, hintText: S.nominal, hintStyle: const TextStyle(color: Colors.black54)),
          ),
        ),
        if (amountCtrl.text.isNotEmpty)
          IconButton(onPressed: () => setState(() => amountCtrl.clear()), icon: const Icon(Icons.close, size: 18)),
      ]),
    );
  }

  Widget _noteField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: const Color(0xFFD9D9DE), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        const Icon(Icons.edit_outlined, size: 18, color: Color(0xFF374151)),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: noteCtrl, style: const TextStyle(color: Colors.black), decoration: InputDecoration(border: InputBorder.none, hintText: S.note, hintStyle: const TextStyle(color: Colors.black54)))),
        if (noteCtrl.text.isNotEmpty)
          IconButton(onPressed: () => setState(() => noteCtrl.clear()), icon: const Icon(Icons.close, size: 18)),
      ]),
    );
  }

  Widget _dateFields() {
    Widget box(TextEditingController c, String hint, int maxLen) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: const Color(0xFFD9D9DE), borderRadius: BorderRadius.circular(14)),
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(maxLen)],
            style: const TextStyle(color: Colors.black),
            decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: const TextStyle(color: Colors.black54)),
          ),
        ),
      );
    }
    return Row(children: [box(ddCtrl, 'DD', 2), const SizedBox(width: 10), box(mmCtrl, 'MM', 2), const SizedBox(width: 10), box(yyyyCtrl, 'YYYY', 4)]);
  }

  Widget _sectionLabel(String text) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF374151))),
      ),
    );
  }

  Widget _categoryBox(bool isIncome) {
    final cats = categories;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFB9B9C2))),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: cats.map((c) {
          final name = c['name'] as String;
          final selected = category == name;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() => category = name),
              child: Column(children: [
                Container(
                  width: 54, height: 54,
                  decoration: BoxDecoration(color: c['color'] as Color, borderRadius: BorderRadius.circular(14), border: selected ? Border.all(color: const Color(0xFF1F1B2E), width: 2) : null),
                  child: Icon(c['icon'] as IconData, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: Colors.black, fontWeight: selected ? FontWeight.w800 : FontWeight.w500)),
              ]),
            ),
          );
        }).toList()),
        if (isIncome) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => setState(() {
              category = 'Tabungan';
              final planWallet = widget.finance.savings.walletId;
              if (planWallet != null && widget.finance.wallets.any((w) => w.id == planWallet)) {
                walletId = planWallet;
              }
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(color: category == 'Tabungan' ? const Color(0xFFDCD3F7) : const Color(0xFFE7E2F3), borderRadius: BorderRadius.circular(999), border: category == 'Tabungan' ? Border.all(color: const Color(0xFF5B21B6)) : null),
              child: Text(S.savings, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _walletBox() {
    final wallets = widget.finance.wallets;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFB9B9C2))),
      child: wallets.isEmpty
          ? const SizedBox.shrink()
          : Wrap(
              spacing: 10, runSpacing: 10,
              children: wallets.map((w) {
                final selected = walletId == w.id;
                final style = _walletStyle(w.name, w.colorKey);
                final logo = _walletLogo(w.name, w.colorKey);
                final isGopay = w.colorKey == 'gopay' || w.name.toLowerCase().contains('gopay');
                return GestureDetector(
                  onTap: () => setState(() => walletId = w.id),
                  child: Container(
                    width: 96,
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: style.bg,
                      borderRadius: BorderRadius.circular(999),
                      border: selected ? Border.all(color: const Color(0xFF111827), width: 2) : null,
                    ),
                    alignment: Alignment.center,
                    child: logo != null
                        ? SizedBox(
                            height: isGopay ? 16 : 20,
                            child: Image.asset(
                              logo,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Text(style.label, style: TextStyle(color: style.fg, fontWeight: FontWeight.w800, fontSize: 11), overflow: TextOverflow.ellipsis),
                            ),
                          )
                        : Text(style.label, style: TextStyle(color: style.fg, fontWeight: FontWeight.w800, fontSize: 11), overflow: TextOverflow.ellipsis),
                  ),
                );
              }).toList(),
            ),
    );
  }

  String? _walletLogo(String name, String key) {
    final n = name.toLowerCase();
    if (n.contains('wondr') || n.contains('bni') || key == 'bni') return 'assets/logos/wondr.png';
    if (n.contains('bca') || key == 'bca') return 'assets/logos/bca.png';
    if (n.contains('shopee') || key == 'shopee') return 'assets/logos/shopeepay.png';
    if (n.contains('gopay') || key == 'gopay') return 'assets/logos/gopay.png';
    if (n.contains('brimo') || n.contains('bri') || key == 'bri') return 'assets/logos/brimo.png';
    if (n.contains('dana') || key == 'dana') return 'assets/logos/dana.png';
    if (n.contains('ovo') || key == 'ovo') return 'assets/logos/ovo-e.png';
    return null;
  }

  _WalletStyle _walletStyle(String name, String key) {
    final n = name.toLowerCase();
    if (n.contains('wondr') || n.contains('bni') || key == 'bni') return const _WalletStyle('wondr', Color(0xFFF15A23), Colors.white);
    if (n.contains('bca') || key == 'bca') return const _WalletStyle('BCA', Color(0xFF0060AF), Colors.white);
    if (n.contains('shopee') || key == 'shopee') return const _WalletStyle('ShopeePay', Color(0xFFEE4D2D), Colors.white);
    if (n.contains('bri') || key == 'bri') return const _WalletStyle('BRImo', Color(0xFF003A70), Colors.white);
    if (n.contains('gopay') || key == 'gopay') return const _WalletStyle('gopay', Color(0xFF00AEEF), Colors.white);
    if (n.contains('ovo') || key == 'ovo') return const _WalletStyle('OVO', Color(0xFF4C2A86), Colors.white);
    if (n.contains('dana') || key == 'dana') return const _WalletStyle('DANA', Color(0xFF118EEA), Colors.white);
    return _WalletStyle(name, const Color(0xFF6D28D9), Colors.white);
  }
}

class _WalletStyle {
  final String label;
  final Color bg;
  final Color fg;
  const _WalletStyle(this.label, this.bg, this.fg);
}

class _Thousands extends TextInputFormatter {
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
    final f = buf.toString();
    return TextEditingValue(text: f, selection: TextSelection.collapsed(offset: f.length));
  }
}



