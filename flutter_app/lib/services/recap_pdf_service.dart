import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/finance.dart';

String _monthName(int m, {required bool en}) {
  const id = ['Januari','Februari','Maret','April','Mei','Juni','Juli','Agustus','September','Oktober','November','Desember'];
  const enm = ['January','February','March','April','May','June','July','August','September','October','November','December'];
  final list = en ? enm : id;
  return list[(m - 1).clamp(0, 11)];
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
  return '${neg ? '-Rp ' : 'Rp '}$buf';
}

String _fmtDate(DateTime d) {
  const months = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'];
  final m = months[(d.month - 1).clamp(0, 11)];
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} $m ${d.year}, $hh:$mm';
}

Future<void> shareMonthlyRecapPdf({
  required int year,
  required int month,
  required List<Txn> txns,
  required bool en,
  String? Function(String id)? walletNameById,
}) async {
  final monthLabel = '${_monthName(month, en: en)} $year';
  final income = txns.where((t) => t.kind == 'income').fold<int>(0, (s, t) => s + t.amount);
  final expense = txns.where((t) => t.kind == 'expense').fold<int>(0, (s, t) => s + t.amount);
  final balance = income - expense;
  final sorted = [...txns]..sort((a, b) => a.date.compareTo(b.date));
  final now = DateTime.now();
  final printedAt = '${now.day} ${_monthName(now.month, en: false)} ${now.year}';

  final doc = pw.Document();
  final baseFont = await PdfGoogleFonts.nunitoSansRegular();
  final boldFont = await PdfGoogleFonts.nunitoSansBold();
  final semiFont = await PdfGoogleFonts.nunitoSansSemiBold();

  final titleStyle = pw.TextStyle(font: boldFont, fontSize: 22, color: PdfColors.white);
  final hStyle = pw.TextStyle(font: boldFont, fontSize: 12, color: PdfColor.fromHex('#1F1B2E'));
  final small = pw.TextStyle(font: baseFont, fontSize: 9, color: PdfColor.fromHex('#6B7280'));
  final cell = pw.TextStyle(font: baseFont, fontSize: 9, color: PdfColor.fromHex('#1F1B2E'));
  final cellBold = pw.TextStyle(font: semiFont, fontSize: 9, color: PdfColor.fromHex('#1F1B2E'));

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        margin: const pw.EdgeInsets.all(28),
        theme: pw.ThemeData.withFont(base: baseFont, bold: boldFont),
        buildBackground: (ctx) => pw.Container(color: PdfColor.fromHex('#FAFAFC')),
      ),
      header: (ctx) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromHex('#5B21B6'),
          borderRadius: pw.BorderRadius.circular(14),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('DOKA', style: titleStyle),
                pw.SizedBox(height: 4),
                pw.Text(en ? 'Monthly Financial Recap' : 'Rekap Keuangan Bulanan',
                    style: pw.TextStyle(font: semiFont, fontSize: 11, color: PdfColor.fromHex('#E9D5FF'))),
              ]),
            ),
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(monthLabel, style: pw.TextStyle(font: boldFont, fontSize: 14, color: PdfColors.white)),
              pw.SizedBox(height: 4),
              pw.Text(en ? 'Generated from DOKA App' : 'Dibuat dari Aplikasi DOKA',
                  style: pw.TextStyle(font: baseFont, fontSize: 8, color: PdfColor.fromHex('#DDD6FE'))),
            ]),
          ],
        ),
      ),
      footer: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('DOKA $printedAt', style: small),
            pw.Text('${ctx.pageNumber}/${ctx.pagesCount}', style: small),
          ],
        ),
      ),
      build: (ctx) => [
        pw.SizedBox(height: 16),
        pw.Row(children: [
          _summaryBox(en ? 'Income' : 'Pemasukan', _fmtRp(income), '#059669', '#ECFDF5', boldFont, semiFont),
          pw.SizedBox(width: 10),
          _summaryBox(en ? 'Expense' : 'Pengeluaran', _fmtRp(expense), '#E11D48', '#FFF1F2', boldFont, semiFont),
          pw.SizedBox(width: 10),
          _summaryBox(en ? 'Balance' : 'Selisih', _fmtRp(balance), '#1F1B2E', '#F5F3FF', boldFont, semiFont),
        ]),
        pw.SizedBox(height: 18),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(10), border: pw.Border.all(color: PdfColor.fromHex('#E5E7EB'))),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(en ? 'Total transactions' : 'Total transaksi', style: hStyle)),
            pw.Text('${sorted.length}', style: pw.TextStyle(font: boldFont, fontSize: 12, color: PdfColor.fromHex('#5B21B6'))),
          ]),
        ),
        pw.SizedBox(height: 12),
        pw.Text(en ? 'Transaction History' : 'Riwayat Transaksi', style: pw.TextStyle(font: boldFont, fontSize: 14, color: PdfColor.fromHex('#1F1B2E'))),
        pw.SizedBox(height: 8),
        if (sorted.isEmpty)
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(18),
            decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(10), border: pw.Border.all(color: PdfColor.fromHex('#E5E7EB'))),
            child: pw.Text(en ? 'No transactions in this month.' : 'Belum ada transaksi di bulan ini.', style: small),
          )
        else
          pw.Table(
            border: pw.TableBorder.all(color: PdfColor.fromHex('#E5E7EB'), width: 0.6),
            columnWidths: {
              0: const pw.FlexColumnWidth(2.6),
              1: const pw.FlexColumnWidth(2.0),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(2.0),
              4: const pw.FlexColumnWidth(2.0),
            },
            children: [
              pw.TableRow(
                decoration: pw.BoxDecoration(color: PdfColor.fromHex('#F3EEFF')),
                children: [
                  _th(en ? 'Date' : 'Tanggal', semiFont),
                  _th(en ? 'Title' : 'Judul', semiFont),
                  _th(en ? 'Category' : 'Kategori', semiFont),
                  _th(en ? 'Wallet' : 'Dompet', semiFont),
                  _th(en ? 'Amount' : 'Nominal', semiFont, align: pw.TextAlign.right),
                ],
              ),
              ...sorted.map((t) {
                final isIncome = t.kind == 'income';
                final amtColor = isIncome ? PdfColor.fromHex('#059669') : PdfColor.fromHex('#E11D48');
                final sign = isIncome ? '+' : '-';
                final wallet = walletNameById?.call(t.walletId) ?? t.walletId;
                return pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColors.white),
                  children: [
                    _td(_fmtDate(t.date), cell),
                    _td(t.title, cellBold),
                    _td(t.category, cell),
                    _td(wallet, cell),
                    _td('$sign ${_fmtRp(t.amount)}', pw.TextStyle(font: semiFont, fontSize: 9, color: amtColor), align: pw.TextAlign.right),
                  ],
                );
              }),
            ],
          ),
      ],
    ),
  );

  final bytes = await doc.save();
  final fileName = 'DOKA_Rekap_${year}_${month.toString().padLeft(2, '0')}.pdf';
  await Printing.sharePdf(bytes: bytes, filename: fileName);
}

pw.Widget _summaryBox(String label, String value, String valueHex, String bgHex, pw.Font bold, pw.Font semi) {
  return pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex(bgHex),
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: PdfColor.fromHex('#E5E7EB')),
      ),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(label, style: pw.TextStyle(font: semi, fontSize: 9, color: PdfColor.fromHex('#6B7280'))),
        pw.SizedBox(height: 6),
        pw.Text(value, style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColor.fromHex(valueHex))),
      ]),
    ),
  );
}

pw.Widget _th(String text, pw.Font font, {pw.TextAlign align = pw.TextAlign.left}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
    child: pw.Text(text, style: pw.TextStyle(font: font, fontSize: 9, color: PdfColor.fromHex('#5B21B6')), textAlign: align),
  );
}

pw.Widget _td(String text, pw.TextStyle style, {pw.TextAlign align = pw.TextAlign.left}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    child: pw.Text(text, style: style, textAlign: align),
  );
}
