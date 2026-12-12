import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

typedef JsonMap = Map<String, dynamic>;

class PrintService {
  static final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  static String _fmtQty(num v) {
    final d = v.toDouble();
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  static Future<void> printInvoice({
    required String invoiceNo,
    required String customerName,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    required bool isThermal80,
    String? driverOrPlate,
    String? deliveryAddress,
  }) async {
    final doc = pw.Document();
    final nowStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final hasDriver = driverOrPlate != null && driverOrPlate.trim().isNotEmpty;
    final hasAddress = deliveryAddress != null && deliveryAddress.trim().isNotEmpty;

    if (isThermal80) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          margin: const pw.EdgeInsets.all(10),
          build: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
              ),
              pw.Center(child: pw.Text('Toko Bahan Bangunan', style: const pw.TextStyle(fontSize: 9))),
              pw.Divider(thickness: 0.8),
              pw.Text('Faktur : $invoiceNo', style: const pw.TextStyle(fontSize: 9)),
              pw.Text('Tgl    : $nowStr', style: const pw.TextStyle(fontSize: 9)),
              pw.Text('Klien  : $customerName', style: const pw.TextStyle(fontSize: 9)),
              if (hasDriver) pw.Text('Sopir  : ${driverOrPlate.trim()}', style: const pw.TextStyle(fontSize: 9)),
              if (hasAddress) pw.Text('Alamat : ${deliveryAddress.trim()}', style: const pw.TextStyle(fontSize: 9)),
              pw.Divider(thickness: 0.8),
              ...items.map((it) {
                final qty = _fmtQty(it['qty'] as num);
                final unit = it['unit'] ?? 'Unit';
                return pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('${it['product_name']}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('$qty $unit x ${_rp.format(it['sell_price'])}', style: const pw.TextStyle(fontSize: 8.5)),
                          pw.Text(_rp.format(it['subtotal']), style: const pw.TextStyle(fontSize: 8.5)),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              pw.Divider(thickness: 0.8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('TOTAL', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  pw.Text(_rp.format(total), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                ],
              ),
              if (remainingDebt > 0) ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Dibayar', style: const pw.TextStyle(fontSize: 9)),
                    pw.Text(_rp.format(paid), style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Sisa Bon', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                    pw.Text(_rp.format(remainingDebt), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ],
              pw.SizedBox(height: 8),
              pw.Center(child: pw.Text('Terima Kasih', style: const pw.TextStyle(fontSize: 9))),
            ],
          ),
        ),
      );
    } else {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (ctx) => [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                    pw.Text('Toko Bahan Bangunan & Material Proyek'),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('FAKTUR PENJUALAN', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.Text('No: $invoiceNo'),
                    pw.Text('Tanggal: $nowStr'),
                  ],
                ),
              ],
            ),
            pw.Divider(),
            pw.Text('Kepada Yth : $customerName', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            if (hasAddress) pw.Text('Alamat Kirim : ${deliveryAddress.trim()}'),
            if (hasDriver) pw.Text('Sopir / Armada : ${driverOrPlate.trim()}'),
            pw.SizedBox(height: 12),
            pw.TableHelper.fromTextArray(
              headers: ['No', 'Nama Barang', 'Qty', 'Satuan', 'Harga Satuan', 'Subtotal'],
              data: List.generate(items.length, (i) {
                final it = items[i];
                return [
                  '${i + 1}',
                  it['product_name'],
                  _fmtQty(it['qty'] as num),
                  it['unit'] ?? 'Unit',
                  _rp.format(it['sell_price']),
                  _rp.format(it['subtotal']),
                ];
              }),
            ),
            pw.SizedBox(height: 12),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('TOTAL TAGIHAN : ${_rp.format(total)}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  if (remainingDebt > 0) ...[
                    pw.Text('Dibayar Awal : ${_rp.format(paid)}'),
                    pw.Text('Sisa Bon Piutang : ${_rp.format(remainingDebt)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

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
    final nowStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Toko Bahan Bangunan & Material Proyek'),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('SURAT JALAN PENGIRIMAN', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Ref. Faktur: $invoiceNo'),
                  pw.Text('Waktu Kirim: $nowStr'),
                ],
              ),
            ],
          ),
          pw.Divider(),
          pw.Text('Penerima / Proyek : $customerName', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Text('Alamat Tujuan     : ${deliveryAddress.isEmpty ? '-' : deliveryAddress}'),
          pw.Text('Sopir / Kendaraan : ${driverOrPlate.isEmpty ? '-' : driverOrPlate}'),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: ['No', 'Nama Material / Barang', 'Jumlah', 'Satuan', 'Asal Stok'],
            data: List.generate(items.length, (i) {
              final it = items[i];
              final loc = it['source_location'] == 'gudang' ? 'Gudang' : 'Display Toko';
              return [
                '${i + 1}',
                it['product_name'],
                _fmtQty(it['qty'] as num),
                it['unit'] ?? 'Unit',
                loc,
              ];
            }),
          ),
          pw.SizedBox(height: 36),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
            children: [
              pw.Column(children: [pw.Text('Penerima Barang,'), pw.SizedBox(height: 45), pw.Text('( ............................ )')]),
              pw.Column(children: [pw.Text('Sopir / Pengirim,'), pw.SizedBox(height: 45), pw.Text('( ${driverOrPlate.isEmpty ? '............................' : driverOrPlate} )')]),
              pw.Column(children: [pw.Text('Hormat Kami,'), pw.SizedBox(height: 45), pw.Text('( UD GELORA JAYA )')]),
            ],
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  static Future<void> printBarcodeLabel({
    String? name,
    String? productName,
    String? barcode,
    String? barcodeCode,
    String? code,
    num? price,
    num? priceRetail,
    num? retailPrice,
    String? unit,
    num? copies,
  }) async {
    final doc = pw.Document();
    final labelName = (name ?? productName ?? 'Barang').trim();
    final labelCode = (barcodeCode ?? barcode ?? code ?? 'GJ-000000').trim();
    final labelPrice = (priceRetail ?? price ?? retailPrice ?? 0).toDouble();
    final unitText = (unit ?? '').trim();
    final unitSuffix = unitText.isNotEmpty ? ' / $unitText' : '';
    final totalCopies = (copies ?? 1).toInt().clamp(1, 200);

    for (int i = 0; i < totalCopies; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: const PdfPageFormat(
            50 * PdfPageFormat.mm,
            30 * PdfPageFormat.mm,
            marginAll: 2 * PdfPageFormat.mm,
          ),
          build: (ctx) => pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: labelCode.isEmpty ? 'GJ-000000' : labelCode,
                width: 21 * PdfPageFormat.mm,
                height: 21 * PdfPageFormat.mm,
                drawText: false,
              ),
              pw.SizedBox(width: 2.5 * PdfPageFormat.mm),
              pw.Expanded(
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'UD GELORA JAYA',
                      style: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.SizedBox(height: 1.5),
                    pw.Text(
                      labelName,
                      maxLines: 2,
                      overflow: pw.TextOverflow.clip,
                      style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.SizedBox(height: 1.5),
                    pw.Text(
                      labelCode,
                      maxLines: 1,
                      style: const pw.TextStyle(fontSize: 6),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      '${_rp.format(labelPrice)}$unitSuffix',
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  static Future<void> printCustomerStatement({
    required String customerName,
    String? projectName,
    String? phone,
    required double currentDebt,
    required List<JsonMap> entries,
  }) async {
    final doc = pw.Document();
    final nowStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('UD GELORA JAYA', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Toko Bahan Bangunan & Material Proyek'),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('REKENING KORAN BON PROYEK', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Dicetak: $nowStr'),
                ],
              ),
            ],
          ),
          pw.Divider(),
          pw.Text('Nama Klien / Pemborong : $customerName', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          if (projectName != null && projectName.trim().isNotEmpty)
            pw.Text('Nama Proyek            : ${projectName.trim()}'),
          if (phone != null && phone.trim().isNotEmpty)
            pw.Text('No. WhatsApp           : ${phone.trim()}'),
          pw.SizedBox(height: 6),
          pw.Text(
            'SISA SALDO TAGIHAN SAAT INI : ${_rp.format(currentDebt)}',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['Tanggal', 'Referensi', 'Keterangan Mutasi', 'Bon (+)', 'Bayar/Retur (-)', 'Saldo Bon'],
            data: entries.map((e) {
              final debit = (e['debit'] as num).toDouble();
              final credit = (e['credit'] as num).toDouble();
              final bal = (e['balance'] as num).toDouble();
              return [
                e['date_str'] ?? '-',
                e['ref'] ?? '-',
                e['description'] ?? '-',
                debit > 0 ? _rp.format(debit) : '-',
                credit > 0 ? _rp.format(credit) : '-',
                _rp.format(bal),
              ];
            }).toList(),
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }
}
