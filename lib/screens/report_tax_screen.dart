import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/print_service.dart';
import '../services/sync_offline_service.dart';
import '../services/whatsapp_service.dart';

typedef JsonMap = Map<String, dynamic>;

class ReportTaxScreen extends StatefulWidget {
  const ReportTaxScreen({super.key});

  @override
  State<ReportTaxScreen> createState() => _ReportTaxScreenState();
}

class _ReportTaxScreenState extends State<ReportTaxScreen> {
  final _supabase = Supabase.instance.client;
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  String _period = 'harian';
  DateTime _anchorDate = DateTime.now();
  bool _loading = true;

  List<JsonMap> _sales = [];
  List<JsonMap> _topProducts = [];
  List<JsonMap> _expenses = [];
  List<JsonMap> _driverSummaries = [];

  double _grossRevenue = 0;
  double _totalDiscount = 0;
  double _netRevenue = 0;
  double _totalCogs = 0;
  double _grossProfit = 0;
  double _totalExpenses = 0;
  double _netRealProfit = 0;
  double _pphFinalUmkm = 0;
  double _newDebtIssued = 0;

  @override
  void initState() {
    super.initState();
    _fetchReport();
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    super.dispose();
  }

  void _onAutoSync() {
    _fetchReport(silent: true);
  }

  DateTimeRange _getRange() {
    final d = _anchorDate;
    if (_period == 'harian') {
      final start = DateTime(d.year, d.month, d.day);
      return DateTimeRange(start: start, end: start.add(const Duration(days: 1)));
    } else if (_period == 'mingguan') {
      final start = DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
      return DateTimeRange(start: start, end: start.add(const Duration(days: 7)));
    } else if (_period == 'bulanan') {
      final start = DateTime(d.year, d.month, 1);
      final end = DateTime(d.year, d.month + 1, 1);
      return DateTimeRange(start: start, end: end);
    } else {
      final start = DateTime(d.year, 1, 1);
      final end = DateTime(d.year + 1, 1, 1);
      return DateTimeRange(start: start, end: end);
    }
  }

  String _fmtQty(num v) {
    final d = v.toDouble();
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  Future<void> _fetchReport({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final range = _getRange();
      final startUtc = range.start.toUtc().toIso8601String();
      final endUtc = range.end.toUtc().toIso8601String();

      final salesData = await _supabase
          .from('sales')
          .select('*, sale_items(*, products(unit, stock_display, stock_warehouse))')
          .gte('created_at', startUtc)
          .lt('created_at', endUtc)
          .order('created_at', ascending: false);

      List<JsonMap> expenseRows = [];
      try {
        final expData = await _supabase
            .from('store_expenses')
            .select()
            .gte('created_at', startUtc)
            .lt('created_at', endUtc)
            .order('created_at', ascending: false);
        expenseRows = List<JsonMap>.from(expData);
      } catch (_) {}

      double gross = 0;
      double disc = 0;
      double net = 0;
      double cogs = 0;
      double debt = 0;

      final Map<String, JsonMap> productSummary = {};
      final Map<String, JsonMap> driverMap = {};

      for (var s in salesData) {
        gross += (s['subtotal'] as num).toDouble();
        disc += (s['discount'] as num).toDouble();
        net += (s['total_amount'] as num).toDouble();
        debt += (s['remaining_debt'] as num).toDouble();

        final driverRaw = (s['driver_info'] ?? '').toString().trim();
        if (driverRaw.isNotEmpty) {
          final dKey = driverRaw.toLowerCase();
          if (!driverMap.containsKey(dKey)) {
            driverMap[dKey] = {
              'driver_name': driverRaw,
              'trip_count': 0,
              'total_value': 0.0,
              'routes': <String>[],
            };
          }
          driverMap[dKey]!['trip_count'] = (driverMap[dKey]!['trip_count'] as int) + 1;
          driverMap[dKey]!['total_value'] =
              (driverMap[dKey]!['total_value'] as double) + (s['total_amount'] as num).toDouble();
          final addr = (s['delivery_address'] ?? '').toString().trim();
          final client = (s['customer_name_walkin'] ?? 'Pembeli').toString();
          (driverMap[dKey]!['routes'] as List<String>)
              .add('${s['invoice_number']} • $client${addr.isNotEmpty ? ' ($addr)' : ''}');
        }

        final items = s['sale_items'] as List? ?? [];
        for (var it in items) {
          final qty = (it['qty'] as num).toDouble();
          final cost = (it['cost_price_snapshot'] as num).toDouble();
          final sub = (it['subtotal'] as num).toDouble();
          cogs += cost * qty;

          final prodKey = (it['product_id'] ?? it['product_name']).toString();
          final prodMeta = it['products'] is Map ? JsonMap.from(it['products'] as Map) : <String, dynamic>{};
          final unit = (prodMeta['unit'] ?? 'Unit').toString();
          final stockDisp = (prodMeta['stock_display'] as num?)?.toDouble() ?? 0;
          final stockWh = (prodMeta['stock_warehouse'] as num?)?.toDouble() ?? 0;

          if (!productSummary.containsKey(prodKey)) {
            productSummary[prodKey] = {
              'product_name': it['product_name'],
              'unit': unit,
              'total_qty': 0.0,
              'total_sales': 0.0,
              'total_profit': 0.0,
              'current_stock': stockDisp + stockWh,
            };
          }
          productSummary[prodKey]!['total_qty'] = (productSummary[prodKey]!['total_qty'] as double) + qty;
          productSummary[prodKey]!['total_sales'] = (productSummary[prodKey]!['total_sales'] as double) + sub;
          productSummary[prodKey]!['total_profit'] =
              (productSummary[prodKey]!['total_profit'] as double) + (sub - (cost * qty));
        }
      }

      double expTotal = 0;
      for (var ex in expenseRows) {
        expTotal += (ex['amount'] as num).toDouble();
      }

      final sortedProducts = productSummary.values.toList()
        ..sort((a, b) => (b['total_qty'] as double).compareTo(a['total_qty'] as double));

      final sortedDrivers = driverMap.values.toList()
        ..sort((a, b) => (b['trip_count'] as int).compareTo(a['trip_count'] as int));

      final gProfit = net - cogs;

      if (mounted) {
        setState(() {
          _sales = List<JsonMap>.from(salesData);
          _topProducts = sortedProducts;
          _expenses = expenseRows;
          _driverSummaries = sortedDrivers;
          _grossRevenue = gross;
          _totalDiscount = disc;
          _netRevenue = net;
          _totalCogs = cogs;
          _grossProfit = gProfit;
          _totalExpenses = expTotal;
          _netRealProfit = gProfit - expTotal;
          _pphFinalUmkm = net * 0.005;
          _newDebtIssued = debt;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showAddExpenseSheet() {
    String category = 'Solar / BBM Armada';
    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final personCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            left: 16,
            right: 16,
            top: 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.money_off, color: Colors.brown),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Catat Pengeluaran Operasional Toko',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Kategori Pengeluaran'),
                  items: const [
                    DropdownMenuItem(value: 'Solar / BBM Armada', child: Text('Solar / BBM Armada')),
                    DropdownMenuItem(value: 'Ongkos Kuli / Bongkar Muat', child: Text('Ongkos Kuli / Bongkar Muat')),
                    DropdownMenuItem(value: 'Gaji / Kasbon Karyawan', child: Text('Gaji / Kasbon Karyawan')),
                    DropdownMenuItem(value: 'Listrik, Air & Internet', child: Text('Listrik, Air & Internet')),
                    DropdownMenuItem(value: 'Perlengkapan Toko', child: Text('Perlengkapan Toko (Plastik/Rafia/ATK)')),
                    DropdownMenuItem(value: 'Lain-lain', child: Text('Lain-lain')),
                  ],
                  onChanged: (v) => setSheet(() => category = v!),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan Rincian',
                    hintText: 'Contoh: Solar Truk Engkel kirim semen',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Nominal Biaya (Rp)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: personCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Sopir / Karyawan Terkait (Opsional)',
                    hintText: 'Contoh: Pak Slamet',
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.brown.shade700),
                  icon: const Icon(Icons.check),
                  label: const Text('Simpan Pengeluaran'),
                  onPressed: () async {
                    final amt = double.tryParse(amountCtrl.text) ?? 0;
                    if (amt <= 0 || descCtrl.text.trim().isEmpty) return;

                    await _supabase.from('store_expenses').insert({
                      'category': category,
                      'description': descCtrl.text.trim(),
                      'amount': amt,
                      'driver_or_staff': personCtrl.text.trim(),
                      'created_by': _supabase.auth.currentUser?.id,
                    });

                    if (ctx.mounted) Navigator.pop(ctx);
                    _fetchReport(silent: true);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showInvoiceDetailSheet(JsonMap sale) {
    final rawItems = sale['sale_items'] as List? ?? [];
    final formattedItems = rawItems.map<JsonMap>((raw) {
      final m = JsonMap.from(raw as Map);
      final prodMeta = m['products'] is Map ? JsonMap.from(m['products'] as Map) : <String, dynamic>{};
      return {
        'product_name': m['product_name'],
        'qty': (m['qty'] as num).toDouble(),
        'unit': (prodMeta['unit'] ?? 'Unit').toString(),
        'source_location': m['source_location'] ?? 'display',
        'cost_price_snapshot': (m['cost_price_snapshot'] as num).toDouble(),
        'sell_price': (m['sell_price'] as num).toDouble(),
        'subtotal': (m['subtotal'] as num).toDouble(),
      };
    }).toList();

    final createdAt = DateTime.parse(sale['created_at']).toLocal();
    final total = (sale['total_amount'] as num).toDouble();
    final paid = (sale['paid_amount'] as num?)?.toDouble() ?? total;
    final remDebt = (sale['remaining_debt'] as num?)?.toDouble() ?? 0.0;
    final discount = (sale['discount'] as num?)?.toDouble() ?? 0.0;
    final phone = (sale['customer_phone_walkin'] ?? '').toString();

    final addressCtrl = TextEditingController(text: (sale['delivery_address'] ?? '').toString());
    final driverCtrl = TextEditingController(text: (sale['driver_info'] ?? '').toString());

    double invoiceProfit = 0;
    for (var it in formattedItems) {
      invoiceProfit += (it['subtotal'] as double) - ((it['cost_price_snapshot'] as double) * (it['qty'] as double));
    }
    invoiceProfit -= discount;

    Future<void> saveDeliveryEdits() async {
      final newAddr = addressCtrl.text.trim();
      final newDriver = driverCtrl.text.trim();
      try {
        await _supabase.from('sales').update({
          'delivery_address': newAddr,
          'driver_info': newDriver,
        }).eq('id', sale['id']);
        sale['delivery_address'] = newAddr;
        sale['driver_info'] = newDriver;
      } catch (_) {}
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long, color: Color(0xFF1E3A8A)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sale['invoice_number'],
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Text('Waktu     : ${DateFormat('dd/MM/yyyy HH:mm').format(createdAt)} WIB'),
              Text('Pelanggan : ${sale['customer_name_walkin'] ?? 'Pembeli Umum'}'),
              Text('Metode    : ${sale['payment_method'].toString().toUpperCase()}'),
              const SizedBox(height: 10),
              TextField(
                controller: driverCtrl,
                decoration: const InputDecoration(
                  labelText: 'Sopir / Kendaraan (Bisa diisi/ubah untuk cetak ulang)',
                  isDense: true,
                  prefixIcon: Icon(Icons.local_shipping, size: 18),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(
                  labelText: 'Alamat Tujuan Pengiriman',
                  isDense: true,
                  prefixIcon: Icon(Icons.location_on, size: 18),
                ),
              ),
              const Divider(height: 18),
              const Text('Rincian Barang Dibeli:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (formattedItems.isEmpty)
                const Text('Tidak ada data item.', style: TextStyle(color: Colors.grey))
              else
                ...formattedItems.map((it) {
                  final loc = it['source_location'] == 'gudang' ? 'Gudang' : 'Display';
                  final itemProfit = (it['subtotal'] as double) -
                      ((it['cost_price_snapshot'] as double) * (it['qty'] as double));
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                it['product_name'],
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Text(
                              _rp.format(it['subtotal']),
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${_fmtQty(it['qty'])} ${it['unit']} x ${_rp.format(it['sell_price'])} ($loc)',
                              style: const TextStyle(fontSize: 12, color: Colors.black87),
                            ),
                            Text(
                              'Laba: ${_rp.format(itemProfit)}',
                              style: TextStyle(fontSize: 11, color: Colors.green.shade800, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              const Divider(height: 18),
              if (discount > 0) Text('Diskon Owner : -${_rp.format(discount)}'),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('TOTAL FAKTUR', style: TextStyle(fontWeight: FontWeight.bold)),
                  Text(_rp.format(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Laba Bersih Faktur', style: TextStyle(color: Colors.green)),
                  Text(_rp.format(invoiceProfit),
                      style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold)),
                ],
              ),
              if (remDebt > 0) ...[
                const SizedBox(height: 4),
                Text('Dibayar Awal : ${_rp.format(paid)}'),
                Text('Sisa Bon     : ${_rp.format(remDebt)}',
                    style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.receipt, size: 18),
                      label: const Text('Struk 80mm'),
                      onPressed: () async {
                        await saveDeliveryEdits();
                        await PrintService.printInvoice(
                          invoiceNo: sale['invoice_number'],
                          customerName: sale['customer_name_walkin'] ?? 'Pembeli Umum',
                          items: formattedItems,
                          total: total,
                          paid: paid,
                          remainingDebt: remDebt,
                          isThermal80: true,
                          driverOrPlate: driverCtrl.text.trim(),
                          deliveryAddress: addressCtrl.text.trim(),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.picture_as_pdf, size: 18),
                      label: const Text('Faktur A4'),
                      onPressed: () async {
                        await saveDeliveryEdits();
                        await PrintService.printInvoice(
                          invoiceNo: sale['invoice_number'],
                          customerName: sale['customer_name_walkin'] ?? 'Pembeli Umum',
                          items: formattedItems,
                          total: total,
                          paid: paid,
                          remainingDebt: remDebt,
                          isThermal80: false,
                          driverOrPlate: driverCtrl.text.trim(),
                          deliveryAddress: addressCtrl.text.trim(),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1E3A8A)),
                      icon: const Icon(Icons.local_shipping, size: 18),
                      label: const Text('Cetak Surat Jalan'),
                      onPressed: () async {
                        await saveDeliveryEdits();
                        await PrintService.printDeliveryNote(
                          invoiceNo: sale['invoice_number'],
                          customerName: sale['customer_name_walkin'] ?? 'Pembeli Umum',
                          deliveryAddress: addressCtrl.text.trim(),
                          driverOrPlate: driverCtrl.text.trim(),
                          items: formattedItems,
                        );
                      },
                    ),
                  ),
                  if (phone.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                        icon: const Icon(Icons.send, size: 18),
                        label: const Text('Kirim WA'),
                        onPressed: () async {
                          await saveDeliveryEdits();
                          await WhatsAppService.sendInvoice(
                            phone: phone,
                            invoiceNo: sale['invoice_number'],
                            customerName: sale['customer_name_walkin'] ?? 'Pembeli Umum',
                            items: formattedItems,
                            total: total,
                            paid: paid,
                            remainingDebt: remDebt,
                            paymentMethod: sale['payment_method'] ?? 'tunai',
                            driverOrPlate: driverCtrl.text.trim(),
                            deliveryAddress: addressCtrl.text.trim(),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportPdfReport() async {
    final doc = pw.Document();
    final range = _getRange();
    final label = '${DateFormat('dd/MM/yyyy').format(range.start)} - ${DateFormat('dd/MM/yyyy').format(range.end.subtract(const Duration(days: 1)))}';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Text('LAPORAN KEUANGAN & PAJAK - UD GELORA JAYA', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          pw.Text('Periode (${_period.toUpperCase()}): $label'),
          pw.Divider(),
          pw.Bullet(text: 'Omzet Bruto: ${_rp.format(_grossRevenue)}'),
          pw.Bullet(text: 'Total Diskon: ${_rp.format(_totalDiscount)}'),
          pw.Bullet(text: 'Omzet Neto (Dasar Pengenaan Pajak): ${_rp.format(_netRevenue)}'),
          pw.Bullet(text: 'Total Modal Barang (HPP): ${_rp.format(_totalCogs)}'),
          pw.Bullet(text: 'Laba Kotor: ${_rp.format(_grossProfit)}'),
          pw.Bullet(text: 'Biaya Operasional Toko: ${_rp.format(_totalExpenses)}'),
          pw.Bullet(text: 'Laba Bersih Riil: ${_rp.format(_netRealProfit)}'),
          pw.Bullet(text: 'Estimasi PPh Final UMKM 0,5% (PP 55/2022): ${_rp.format(_pphFinalUmkm)}'),
          pw.Bullet(text: 'Piutang Bon Baru Periode Ini: ${_rp.format(_newDebtIssued)}'),
          pw.SizedBox(height: 14),
          pw.Text('Rekap Barang Terlaris (Acuan Order / Restock):', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Nama Barang', 'Terjual', 'Sisa Stok', 'Omzet'],
            data: _topProducts.map((p) => [
              p['product_name'],
              '${_fmtQty(p['total_qty'])} ${p['unit']}',
              '${_fmtQty(p['current_stock'])} ${p['unit']}',
              _rp.format(p['total_sales']),
            ]).toList(),
          ),
          if (_expenses.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text('Buku Kas Pengeluaran Operasional (${_expenses.length} Catatan):', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: ['Tanggal', 'Kategori', 'Keterangan', 'Nominal'],
              data: _expenses.map((ex) => [
                DateFormat('dd/MM/yy HH:mm').format(DateTime.parse(ex['created_at']).toLocal()),
                ex['category'] ?? '-',
                ex['description'] ?? '-',
                _rp.format(ex['amount']),
              ]).toList(),
            ),
          ],
          pw.SizedBox(height: 14),
          pw.Text('Rincian Transaksi (${_sales.length} Faktur):', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Tanggal', 'No. Faktur', 'Pelanggan', 'Sopir', 'Total'],
            data: _sales.map((s) => [
              DateFormat('dd/MM/yy HH:mm').format(DateTime.parse(s['created_at']).toLocal()),
              s['invoice_number'],
              s['customer_name_walkin'] ?? '-',
              (s['driver_info'] ?? '-').toString().isEmpty ? '-' : s['driver_info'],
              _rp.format(s['total_amount']),
            ]).toList(),
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => doc.save());
  }

  Future<void> _exportCsvExcel() async {
    final sb = StringBuffer();
    sb.writeln('Tanggal,No_Faktur,Pelanggan,Sopir,Alamat,Metode,Subtotal,Diskon,Omzet_Neto,Sisa_Bon');
    for (var s in _sales) {
      sb.writeln('${s['created_at']},${s['invoice_number']},"${s['customer_name_walkin']}","${s['driver_info'] ?? ''}","${s['delivery_address'] ?? ''}",${s['payment_method']},${s['subtotal']},${s['discount']},${s['total_amount']},${s['remaining_debt']}');
    }
    final uri = Uri.dataFromString(sb.toString(), mimeType: 'text/csv', encoding: utf8);
    await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 720;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'harian', label: Text('Harian')),
                ButtonSegment(value: 'mingguan', label: Text('Mingguan')),
                ButtonSegment(value: 'bulanan', label: Text('Bulanan')),
                ButtonSegment(value: 'tahunan', label: Text('Tahunan')),
              ],
              selected: {_period},
              onSelectionChanged: (s) {
                _period = s.first;
                _fetchReport();
              },
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range, size: 18),
                label: Text(DateFormat('dd MMM yyyy').format(_anchorDate)),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _anchorDate,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2035),
                  );
                  if (picked != null) {
                    _anchorDate = picked;
                    _fetchReport();
                  }
                },
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.brown.shade700),
                onPressed: _showAddExpenseSheet,
                icon: const Icon(Icons.money_off, size: 18),
                label: const Text('+ Pengeluaran'),
              ),
              FilledButton.icon(
                onPressed: _exportPdfReport,
                icon: const Icon(Icons.picture_as_pdf, size: 18),
                label: const Text('PDF Pajak'),
              ),
              OutlinedButton.icon(
                onPressed: _exportCsvExcel,
                icon: const Icon(Icons.table_view, size: 18),
                label: const Text('Excel CSV'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else
            Expanded(
              child: ListView(
                children: [
                  GridView.count(
                    crossAxisCount: isWide ? 3 : 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: isWide ? 2.2 : 1.75,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    children: [
                      _statCard('Omzet Neto (DPP)', _rp.format(_netRevenue), Colors.blue.shade800),
                      _statCard('Laba Kotor', _rp.format(_grossProfit), Colors.green.shade800),
                      _statCard('Biaya Operasional', _rp.format(_totalExpenses), Colors.brown.shade700),
                      _statCard(
                        'Laba Bersih Riil',
                        _rp.format(_netRealProfit),
                        _netRealProfit >= 0 ? Colors.teal.shade800 : Colors.red.shade800,
                      ),
                      _statCard('PPh UMKM (0,5%)', _rp.format(_pphFinalUmkm), Colors.orange.shade900),
                      _statCard('Piutang Bon Baru', _rp.format(_newDebtIssued), Colors.red.shade800),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: ExpansionTile(
                      initiallyExpanded: _topProducts.isNotEmpty,
                      leading: const Icon(Icons.trending_up, color: Color(0xFF1E3A8A)),
                      title: Text(
                        'Barang Terlaris & Acuan Order (${_topProducts.length} Item)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      subtitle: const Text('Urutan barang paling banyak laku untuk menentukan stok kulakan',
                          style: TextStyle(fontSize: 12)),
                      children: _topProducts.isEmpty
                          ? [
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text('Belum ada penjualan barang pada periode ini.'),
                              )
                            ]
                          : _topProducts.map((p) {
                              final remStock = (p['current_stock'] as double);
                              return ListTile(
                                dense: true,
                                title: Text(p['product_name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  'Laku: ${_fmtQty(p['total_qty'])} ${p['unit']}  •  Sisa Stok Total: ${_fmtQty(remStock)} ${p['unit']}',
                                  style: TextStyle(
                                    color: remStock <= 5 ? Colors.red.shade700 : Colors.black87,
                                    fontWeight: remStock <= 5 ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(_rp.format(p['total_sales']), style: const TextStyle(fontWeight: FontWeight.bold)),
                                    Text('Laba ${_rp.format(p['total_profit'])}',
                                        style: TextStyle(fontSize: 11, color: Colors.green.shade800)),
                                  ],
                                ),
                              );
                            }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ExpansionTile(
                      leading: const Icon(Icons.local_shipping, color: Colors.indigo),
                      title: Text(
                        'Rekap Ritase Pengiriman & Sopir (${_driverSummaries.length} Armada)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      subtitle: const Text('Total rit jalan & tujuan kirim per sopir/kendaraan',
                          style: TextStyle(fontSize: 12)),
                      children: _driverSummaries.isEmpty
                          ? [
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text('Belum ada pengiriman dengan data sopir pada periode ini.'),
                              )
                            ]
                          : _driverSummaries.map((d) {
                              final routes = d['routes'] as List<String>;
                              return ListTile(
                                title: Text(
                                  '${d['driver_name']} — ${d['trip_count']} Rit Kirim',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  'Total Muatan: ${_rp.format(d['total_value'])}\n${routes.join('\n')}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                isThreeLine: true,
                              );
                            }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ExpansionTile(
                      leading: const Icon(Icons.account_balance_wallet, color: Colors.brown),
                      title: Text(
                        'Buku Kas Pengeluaran Operasional (${_expenses.length} Catatan)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      subtitle: Text('Total Biaya: ${_rp.format(_totalExpenses)}',
                          style: const TextStyle(fontSize: 12)),
                      children: _expenses.isEmpty
                          ? [
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text('Belum ada pengeluaran operasional dicatat pada periode ini.'),
                              )
                            ]
                          : _expenses.map((ex) {
                              final dt = DateFormat('dd/MM HH:mm').format(DateTime.parse(ex['created_at']).toLocal());
                              final person = (ex['driver_or_staff'] ?? '').toString().trim();
                              return ListTile(
                                dense: true,
                                title: Text('${ex['category']} • ${_rp.format(ex['amount'])}',
                                    style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  '${ex['description']}${person.isNotEmpty ? ' ($person)' : ''} • $dt',
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                  onPressed: () async {
                                    await _supabase.from('store_expenses').delete().eq('id', ex['id']);
                                    _fetchReport(silent: true);
                                  },
                                ),
                              );
                            }).toList(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Daftar Faktur (${_sales.length})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const Text('Ketuk faktur untuk rincian & Surat Jalan',
                          style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_sales.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: Text('Belum ada transaksi pada tanggal ini.')),
                      ),
                    )
                  else
                    ..._sales.map((s) {
                      final itemCount = (s['sale_items'] as List?)?.length ?? 0;
                      final driver = (s['driver_info'] ?? '').toString().trim();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          onTap: () => _showInvoiceDetailSheet(s),
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFE0E7FF),
                            child: Icon(Icons.receipt, color: Color(0xFF1E3A8A)),
                          ),
                          title: Text(
                            '${s['invoice_number']}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          subtitle: Text(
                            '${s['customer_name_walkin']} ($itemCount item)${driver.isNotEmpty ? ' • Sopir: $driver' : ''}\n'
                            '${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(s['created_at']).toLocal())} • ${s['payment_method'].toString().toUpperCase()}',
                          ),
                          isThreeLine: true,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_rp.format(s['total_amount']),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              const SizedBox(width: 4),
                              const Icon(Icons.chevron_right, color: Colors.grey),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, Color color) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            ),
          ],
        ),
      ),
    );
  }
}
