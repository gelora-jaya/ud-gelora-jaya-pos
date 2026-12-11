import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/sync_offline_service.dart';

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
  double _grossRevenue = 0;
  double _totalDiscount = 0;
  double _netRevenue = 0;
  double _totalCogs = 0;
  double _grossProfit = 0;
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

  Future<void> _fetchReport({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final range = _getRange();

      final salesData = await _supabase
          .from('sales')
          .select('*, sale_items(*)')
          .gte('created_at', range.start.toIso8601String())
          .lt('created_at', range.end.toIso8601String())
          .order('created_at', ascending: false);

      double gross = 0;
      double disc = 0;
      double net = 0;
      double cogs = 0;
      double debt = 0;

      for (var s in salesData) {
        gross += (s['subtotal'] as num).toDouble();
        disc += (s['discount'] as num).toDouble();
        net += (s['total_amount'] as num).toDouble();
        debt += (s['remaining_debt'] as num).toDouble();

        final items = s['sale_items'] as List? ?? [];
        for (var it in items) {
          cogs += (it['cost_price_snapshot'] as num).toDouble() * (it['qty'] as num).toDouble();
        }
      }

      if (mounted) {
        setState(() {
          _sales = List<JsonMap>.from(salesData);
          _grossRevenue = gross;
          _totalDiscount = disc;
          _netRevenue = net;
          _totalCogs = cogs;
          _grossProfit = net - cogs;
          _pphFinalUmkm = net * 0.005;
          _newDebtIssued = debt;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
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
          pw.Bullet(text: 'Estimasi PPh Final UMKM 0,5% (PP 55/2022): ${_rp.format(_pphFinalUmkm)}'),
          pw.Bullet(text: 'Piutang Bon Baru Periode Ini: ${_rp.format(_newDebtIssued)}'),
          pw.SizedBox(height: 14),
          pw.Text('Rincian Transaksi (${_sales.length} Faktur):', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Tanggal', 'No. Faktur', 'Pelanggan', 'Metode', 'Total'],
            data: _sales.map((s) => [
              DateFormat('dd/MM/yy HH:mm').format(DateTime.parse(s['created_at']).toLocal()),
              s['invoice_number'],
              s['customer_name_walkin'] ?? '-',
              s['payment_method'].toString().toUpperCase(),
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
    sb.writeln('Tanggal,No_Faktur,Pelanggan,Metode,Subtotal,Diskon,Omzet_Neto,Sisa_Bon');
    for (var s in _sales) {
      sb.writeln('${s['created_at']},${s['invoice_number']},"${s['customer_name_walkin']}",${s['payment_method']},${s['subtotal']},${s['discount']},${s['total_amount']},${s['remaining_debt']}');
    }
    final uri = Uri.dataFromString(sb.toString(), mimeType: 'text/csv', encoding: utf8);
    await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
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
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range),
                label: Text(DateFormat('dd MMM yyyy', 'id_ID').format(_anchorDate)),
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
              FilledButton.icon(onPressed: _exportPdfReport, icon: const Icon(Icons.picture_as_pdf), label: const Text('Cetak / PDF Pajak')),
              OutlinedButton.icon(onPressed: _exportCsvExcel, icon: const Icon(Icons.table_view), label: const Text('Unduh Excel (CSV)')),
            ],
          ),
          const SizedBox(height: 14),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else
            Expanded(
              child: ListView(
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _statCard('Omzet Neto (DPP Pajak)', _rp.format(_netRevenue), Colors.blue.shade800),
                      _statCard('Laba Kotor', _rp.format(_grossProfit), Colors.green.shade800),
                      _statCard('PPh Final UMKM (0,5%)', _rp.format(_pphFinalUmkm), Colors.orange.shade900),
                      _statCard('Piutang Bon Baru', _rp.format(_newDebtIssued), Colors.red.shade800),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Daftar Transaksi (${_sales.length} Faktur)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ..._sales.map((s) => Card(
                        child: ListTile(
                          title: Text('${s['invoice_number']} • ${s['customer_name_walkin']}'),
                          subtitle: Text('${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(s['created_at']).toLocal())} • ${s['payment_method'].toString().toUpperCase()}'),
                          trailing: Text(_rp.format(s['total_amount']), style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      )),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, Color color) {
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 6),
              Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}
