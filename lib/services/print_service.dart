import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';

typedef JsonMap = Map<String, dynamic>;

class PrintService {
  static final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  static Future<void> printBarcodeLabel({
    required String barcodeCode,
    required String productName,
    required double priceRetail,
    required String unit,
    int copies = 1,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll57,
        build: (context) => pw.Column(
          children: List.generate(copies, (_) => pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 10),
            padding: const pw.EdgeInsets.all(4),
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.5)),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold)),
                pw.Text(productName, style: const pw.TextStyle(fontSize: 8), maxLines: 1),
                pw.SizedBox(height: 3),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.code128(),
                  data: barcodeCode,
                  width: 110,
                  height: 32,
                  textStyle: const pw.TextStyle(fontSize: 7),
                ),
                pw.SizedBox(height: 2),
                pw.Text('${_rp.format(priceRetail)} / $unit',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          )),
        ),
      ),
    );
    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  static Future<void> printInvoice({
    required String invoiceNo,
    required String customerName,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    bool isThermal80 = true,
  }) async {
    final doc = pw.Document();
    final format = isThermal80 ? PdfPageFormat.roll80 : PdfPageFormat.a4;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(14),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Center(child: pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold))),
            pw.Center(child: pw.Text('TOKO BAHAN BANGUNAN', style: const pw.TextStyle(fontSize: 8))),
            pw.Divider(),
            pw.Text('Faktur : $invoiceNo', style: const pw.TextStyle(fontSize: 8)),
            pw.Text('Klien  : $customerName', style: const pw.TextStyle(fontSize: 8)),
            pw.Text('Tgl    : ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8)),
            pw.Divider(),
            ...items.map((item) => pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 2),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(child: pw.Text('${item['product_name']} (${item['qty']} ${item['unit']})', style: const pw.TextStyle(fontSize: 8))),
                  pw.Text(_rp.format(item['subtotal']), style: const pw.TextStyle(fontSize: 8)),
                ],
              ),
            )),
            pw.Divider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('TOTAL', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                pw.Text(_rp.format(total), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            if (remainingDebt > 0) ...[
              pw.Text('Dibayar/DP : ${_rp.format(paid)}', style: const pw.TextStyle(fontSize: 8)),
              pw.Text('SISA BON   : ${_rp.format(remainingDebt)}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            ],
            pw.SizedBox(height: 10),
            pw.Center(child: pw.Text('Barang yang sudah dibeli tidak dapat ditukar kecuali perjanjian.', style: const pw.TextStyle(fontSize: 7))),
          ],
        ),
      ),
    );
    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  static Future<void> printDeliveryNote({
    required String invoiceNo,
    required String customerName,
    required String deliveryAddress,
    required String driverOrPlate,
    required List<JsonMap> items,
  }) async {
    final doc = pw.Document();
    final sjNumber = invoiceNo.replaceFirst('INV-', 'SJ-');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Toko & Gudang Bahan Bangunan', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('SURAT JALAN PENGIRIMAN', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.Text('No. SJ   : $sjNumber', style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('Ref. Inv : $invoiceNo', style: const pw.TextStyle(fontSize: 9)),
                    pw.Text('Tanggal  : ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
              ],
            ),
            pw.Divider(thickness: 1.2),
            pw.SizedBox(height: 6),
            pw.Text('Kepada Yth. : $customerName', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            pw.Text('Alamat Kirim: ${deliveryAddress.isEmpty ? '-' : deliveryAddress}', style: const pw.TextStyle(fontSize: 10)),
            pw.Text('Armada/Sopir: ${driverOrPlate.isEmpty ? '-' : driverOrPlate}', style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
              cellStyle: const pw.TextStyle(fontSize: 10),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.center,
                3: pw.Alignment.centerRight,
                4: pw.Alignment.center,
              },
              headers: ['No', 'Nama Barang / Material', 'Asal Stok', 'Jumlah', 'Cek'],
              data: List.generate(items.length, (index) {
                final it = items[index];
                final loc = it['source_location'] == 'gudang' ? 'GUDANG' : 'DISPLAY';
                return [
                  '${index + 1}',
                  it['product_name'],
                  loc,
                  '${it['qty']} ${it['unit']}',
                  '[   ]',
                ];
              }),
            ),
            pw.SizedBox(height: 16),
            pw.Text('Catatan: Mohon periksa jumlah dan kondisi barang sebelum ditandatangani.',
                style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic)),
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                _signatureBox('Bagian Gudang / Toko'),
                _signatureBox('Sopir / Pengirim'),
                _signatureBox('Penerima Proyek'),
              ],
            ),
          ],
        ),
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  static pw.Widget _signatureBox(String roleLabel) {
    return pw.Column(
      children: [
        pw.Text(roleLabel, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(height: 45),
        pw.Text('( ................................ )', style: const pw.TextStyle(fontSize: 9)),
      ],
    );
  }
}
