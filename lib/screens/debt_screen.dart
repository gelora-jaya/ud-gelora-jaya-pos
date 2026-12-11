import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/print_service.dart';
import '../services/sync_offline_service.dart';
import '../widgets/project_return_dialog.dart';

typedef JsonMap = Map<String, dynamic>;

class DebtScreen extends StatefulWidget {
  final JsonMap profile;
  const DebtScreen({super.key, required this.profile});

  @override
  State<DebtScreen> createState() => _DebtScreenState();
}

class _DebtScreenState extends State<DebtScreen> {
  final _supabase = Supabase.instance.client;
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  List<JsonMap> _customers = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCustomers();
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    super.dispose();
  }

  void _onAutoSync() {
    _loadCustomers(silent: true);
  }

  Future<void> _loadCustomers({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final data = await SyncOfflineService.getCustomers(orderByDebt: true);
    if (mounted) {
      setState(() {
        _customers = data;
        _loading = false;
      });
    }
  }

  void _showAddCustomerDialog() {
    final nameCtrl = TextEditingController();
    final projectCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController(text: '25000000');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tambah Pelanggan Proyek (Bon)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Pemborong / Klien')),
              const SizedBox(height: 8),
              TextField(controller: projectCtrl, decoration: const InputDecoration(labelText: 'Nama Proyek')),
              const SizedBox(height: 8),
              TextField(controller: addressCtrl, decoration: const InputDecoration(labelText: 'Alamat Lokasi Proyek')),
              const SizedBox(height: 8),
              TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor WhatsApp')),
              const SizedBox(height: 8),
              TextField(controller: limitCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Limit Maksimal Bon (Rp)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () async {
              await _supabase.from('customers').insert({
                'name': nameCtrl.text.trim(),
                'project_name': projectCtrl.text.trim(),
                'address': addressCtrl.text.trim(),
                'phone': phoneCtrl.text.trim(),
                'credit_limit': double.tryParse(limitCtrl.text) ?? 0,
              });
              if (ctx.mounted) Navigator.pop(ctx);
              _loadCustomers(silent: true);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  void _showPayDebtDialog(JsonMap customer) {
    final amountCtrl = TextEditingController(text: customer['total_debt'].toString());
    final noteCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Terima Cicilan: ${customer['name']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Total Sisa Bon: ${_rp.format(customer['total_debt'])}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
            const SizedBox(height: 12),
            TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nominal Pembayaran (Rp)')),
            const SizedBox(height: 8),
            TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Catatan (mis: Transfer BCA / Tunai)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () async {
              final pay = double.tryParse(amountCtrl.text) ?? 0;
              if (pay <= 0) return;

              final oldDebt = (customer['total_debt'] as num).toDouble();
              final newDebt = (oldDebt - pay).clamp(0.0, double.infinity);

              final offline = await SyncOfflineService.runOrQueue('debt_payment', {
                'customer_id': customer['id'],
                'amount_paid': pay,
                'new_debt': newDebt,
                'received_by': widget.profile['id'],
                'notes': noteCtrl.text.trim(),
              });

              if (ctx.mounted) Navigator.pop(ctx);
              if (offline && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Offline: Pembayaran bon dicatat & otomatis terkirim saat online.'), backgroundColor: Colors.orange),
                );
              }
              _loadCustomers(silent: true);
            },
            child: const Text('Catat Pembayaran'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCustomerStatementSheet(JsonMap customer) async {
    final custId = customer['id'];
    final List<JsonMap> rawEvents = [];

    try {
      final salesRows = await _supabase
          .from('sales')
          .select('*, sale_items(product_name, qty)')
          .eq('customer_id', custId)
          .order('created_at', ascending: true);

      for (var s in salesRows) {
        final dt = DateTime.parse(s['created_at']).toLocal();
        final remDebt = (s['remaining_debt'] as num?)?.toDouble() ?? 0.0;
        final totalAmt = (s['total_amount'] as num?)?.toDouble() ?? 0.0;
        final items = s['sale_items'] as List? ?? [];
        final itemSummary = items.map((it) => '${it['product_name']} (${it['qty']})').join(', ');

        if (remDebt > 0 || s['payment_method'] == 'bon_piutang') {
          rawEvents.add({
            'dt': dt,
            'date_str': DateFormat('dd/MM/yy HH:mm').format(dt),
            'ref': s['invoice_number'] ?? 'Faktur',
            'description': itemSummary.isEmpty ? 'Pengambilan Material' : 'Bon: $itemSummary',
            'debit': remDebt > 0 ? remDebt : totalAmt,
            'credit': 0.0,
          });
        }
      }
    } catch (_) {}

    try {
      final payRows = await _supabase
          .from('debt_payments')
          .select()
          .eq('customer_id', custId)
          .order('created_at', ascending: true);

      for (var p in payRows) {
        final dt = DateTime.parse(p['created_at']).toLocal();
        final amt = (p['amount_paid'] as num?)?.toDouble() ?? 0.0;
        final note = (p['notes'] ?? '').toString().trim();
        rawEvents.add({
          'dt': dt,
          'date_str': DateFormat('dd/MM/yy HH:mm').format(dt),
          'ref': 'CICILAN',
          'description': note.isEmpty ? 'Pembayaran Cicilan Bon' : 'Bayar Bon ($note)',
          'debit': 0.0,
          'credit': amt,
        });
      }
    } catch (_) {}

    try {
      final retRows = await _supabase
          .from('project_returns')
          .select()
          .eq('customer_id', custId)
          .order('created_at', ascending: true);

      for (var r in retRows) {
        final dt = DateTime.parse(r['created_at']).toLocal();
        final val = (r['refund_amount'] ?? r['total_refund'] ?? 0) as num;
        rawEvents.add({
          'dt': dt,
          'date_str': DateFormat('dd/MM/yy HH:mm').format(dt),
          'ref': 'RETUR',
          'description': 'Retur Sisa Material Proyek',
          'debit': 0.0,
          'credit': val.toDouble(),
        });
      }
    } catch (_) {}

    rawEvents.sort((a, b) => (a['dt'] as DateTime).compareTo(b['dt'] as DateTime));

    double runningBalance = 0;
    for (var ev in rawEvents) {
      runningBalance += (ev['debit'] as double) - (ev['credit'] as double);
      ev['balance'] = runningBalance;
    }

    final currentDebt = (customer['total_debt'] as num?)?.toDouble() ?? runningBalance;

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.menu_book, color: Color(0xFF1E3A8A)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Rekening Koran: ${customer['name']}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            Text('Proyek: ${customer['project_name'] ?? '-'} • Sisa Bon: ${_rp.format(currentDebt)}',
                style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.red)),
            const Divider(),
            SizedBox(
              height: 330,
              child: rawEvents.isEmpty
                  ? const Center(child: Text('Belum ada riwayat mutasi transaksi bon untuk klien ini.'))
                  : ListView.builder(
                      itemCount: rawEvents.length,
                      itemBuilder: (_, i) {
                        final ev = rawEvents[i];
                        final debit = ev['debit'] as double;
                        final credit = ev['credit'] as double;
                        final bal = ev['balance'] as double;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            title: Text('${ev['date_str']} • ${ev['ref']}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            subtitle: Text('${ev['description']}\nSaldo Bon: ${_rp.format(bal)}'),
                            isThreeLine: true,
                            trailing: Text(
                              debit > 0 ? '+${_rp.format(debit)}' : '-${_rp.format(credit)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: debit > 0 ? Colors.red.shade700 : Colors.green.shade700,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf, size: 18),
                    label: const Text('Cetak PDF'),
                    onPressed: () => PrintService.printCustomerStatement(
                      customerName: customer['name'] ?? '-',
                      projectName: customer['project_name']?.toString(),
                      phone: customer['phone']?.toString(),
                      currentDebt: currentDebt,
                      entries: rawEvents,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                    icon: const Icon(Icons.send, size: 18),
                    label: const Text('Kirim Mutasi WA'),
                    onPressed: () async {
                      String cleanPhone = (customer['phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
                      if (cleanPhone.startsWith('0')) cleanPhone = '62${cleanPhone.substring(1)}';
                      if (cleanPhone.isEmpty) return;

                      final sb = StringBuffer();
                      sb.writeln('*REKENING KORAN BON PROYEK*');
                      sb.writeln('*UD GELORA JAYA*');
                      sb.writeln('Klien  : ${customer['name']}');
                      sb.writeln('Proyek : ${customer['project_name'] ?? '-'}');
                      sb.writeln('--------------------------------');
                      for (var ev in rawEvents) {
                        final debit = ev['debit'] as double;
                        final credit = ev['credit'] as double;
                        sb.writeln('${ev['date_str']} | ${ev['ref']}');
                        sb.writeln('  ${ev['description']}');
                        sb.writeln('  ${debit > 0 ? 'Bon +${_rp.format(debit)}' : 'Bayar -${_rp.format(credit)}'} (Saldo: ${_rp.format(ev['balance'])})');
                      }
                      sb.writeln('--------------------------------');
                      sb.writeln('*SISA TAGIHAN : ${_rp.format(currentDebt)}*');

                      final uri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(sb.toString())}');
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendWhatsAppReminder(JsonMap customer) async {
    String cleanPhone = customer['phone'].toString().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.startsWith('0')) cleanPhone = '62${cleanPhone.substring(1)}';

    final msg = 'Halo Bapak/Ibu *${customer['name']}*,\n'
        'Kami dari *UD GELORA JAYA* menginformasikan rincian tagihan bon material proyek '
        '(${customer['project_name'] ?? '-'}) saat ini sebesar *${_rp.format(customer['total_debt'])}*.\n'
        'Terima kasih atas kerja samanya.';

    final uri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(msg)}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final totalAllDebt = _customers.fold<double>(0, (sum, c) => sum + ((c['total_debt'] as num?)?.toDouble() ?? 0));
    final isWide = MediaQuery.of(context).size.width >= 680;

    final summaryInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Total Piutang Proyek Beredar', style: TextStyle(fontSize: 13, color: Colors.black87)),
        const SizedBox(height: 4),
        Text(
          _rp.format(totalAllDebt),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.red),
        ),
      ],
    );

    final actionButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.assignment_return, color: Colors.teal, size: 18),
          label: const Text('Retur Sisa Proyek'),
          onPressed: () => showDialog(
            context: context,
            builder: (_) => ProjectReturnDialog(onSuccess: () => _loadCustomers(silent: true)),
          ),
        ),
        FilledButton.icon(
          onPressed: _showAddCustomerDialog,
          icon: const Icon(Icons.person_add, size: 18),
          label: const Text('Klien Proyek Baru'),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Card(
            color: Colors.amber.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: isWide
                  ? Row(
                      children: [
                        Expanded(child: summaryInfo),
                        const SizedBox(width: 12),
                        actionButtons,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summaryInfo,
                        const SizedBox(height: 12),
                        actionButtons,
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _customers.isEmpty
                    ? const Center(child: Text('Belum ada data pelanggan proyek. Ketuk "Klien Proyek Baru".'))
                    : ListView.builder(
                        itemCount: _customers.length,
                        itemBuilder: (ctx, i) {
                          final c = _customers[i];
                          final debt = (c['total_debt'] as num?)?.toDouble() ?? 0;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${c['name']} (${c['project_name'] ?? 'Proyek'})',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      if (debt <= 0)
                                        const Chip(
                                          label: Text('LUNAS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'WA: ${c['phone'] ?? '-'}  •  Sisa Bon: ${_rp.format(debt)}',
                                    style: TextStyle(
                                      color: debt > 0 ? Colors.red.shade800 : Colors.grey.shade700,
                                      fontWeight: debt > 0 ? FontWeight.w600 : FontWeight.normal,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.menu_book, color: Color(0xFF1E3A8A), size: 16),
                                        label: const Text('Rekening Koran'),
                                        onPressed: () => _showCustomerStatementSheet(c),
                                      ),
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.assignment_return, color: Colors.teal, size: 16),
                                        label: const Text('Retur Barang'),
                                        onPressed: () => showDialog(
                                          context: context,
                                          builder: (_) => ProjectReturnDialog(
                                            initialCustomerId: c['id'].toString(),
                                            onSuccess: () => _loadCustomers(silent: true),
                                          ),
                                        ),
                                      ),
                                      if (debt > 0) ...[
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.send, color: Colors.green, size: 16),
                                          label: const Text('Tagih WA'),
                                          onPressed: () => _sendWhatsAppReminder(c),
                                        ),
                                        FilledButton.icon(
                                          icon: const Icon(Icons.payments, size: 16),
                                          label: const Text('Bayar Bon'),
                                          onPressed: () => _showPayDebtDialog(c),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
