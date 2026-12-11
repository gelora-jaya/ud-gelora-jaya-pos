import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class ProjectReturnDialog extends StatefulWidget {
  final String? initialCustomerId;
  final VoidCallback onSuccess;

  const ProjectReturnDialog({
    super.key,
    this.initialCustomerId,
    required this.onSuccess,
  });

  @override
  State<ProjectReturnDialog> createState() => _ProjectReturnDialogState();
}

class _ProjectReturnDialogState extends State<ProjectReturnDialog> {
  final _supabase = Supabase.instance.client;
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  List> _customers = [];
  List> _products = [];

  String? _selectedCustomerId;
  String? _selectedProductId;
  final _qtyCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();

  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _selectedCustomerId = widget.initialCustomerId;
    _loadData();
  }

  Future<void> _loadData() async {
    final custData = await _supabase.from('customers').select().order('name');
    final prodData = await _supabase.from('products').select().order('name');

    if (mounted) {
      setState(() {
        _customers = List>.from(custData);
        _products = List>.from(prodData);

        if (_selectedCustomerId == null && _customers.isNotEmpty) {
          _selectedCustomerId = _customers.first['id'].toString();
        }
        if (_products.isNotEmpty) {
          _selectedProductId = _products.first['id'].toString();
          _priceCtrl.text = (_products.first['price_project'] ?? _products.first['price_retail'] ?? 0).toString();
        }
        _loading = false;
      });
    }
  }

  Map<String, dynamic>? get _selectedCustomer {
    if (_selectedCustomerId == null) return null;
    try {
      return _customers.firstWhere((c) => c['id'].toString() == _selectedCustomerId);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? get _selectedProduct {
    if (_selectedProductId == null) return null;
    try {
      return _products.firstWhere((p) => p['id'].toString() == _selectedProductId);
    } catch (_) {
      return null;
    }
  }

  double get _qty => double.tryParse(_qtyCtrl.text) ?? 0;
  double get _unitPrice => double.tryParse(_priceCtrl.text) ?? 0;
  double get _totalReturn => _qty * _unitPrice;

  Future<void> _submitReturn() async {
    if (_selectedProductId == null || _qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih barang dan masukkan jumlah retur lebih dari 0.'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final result = await _supabase.rpc('process_project_return', params: {
        'p_customer_id': _selectedCustomerId,
        'p_product_id': _selectedProductId,
        'p_qty': _qty,
        'p_unit_refund_price': _unitPrice,
        'p_notes': _notesCtrl.text.trim(),
      });

      final cust = _selectedCustomer;
      final prod = _selectedProduct;
      widget.onSuccess();

      if (mounted) {
        Navigator.pop(context);
        _showSummaryDialog(
          customer: cust,
          product: prod!,
          qty: _qty,
          result: Map<String, dynamic>.from(result),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memproses retur: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showSummaryDialog({
    required Map<String, dynamic>? customer,
    required Map<String, dynamic> product,
    required double qty,
    required Map<String, dynamic> result,
  }) {
    final totalRefund = (result['total_refund'] as num).toDouble();
    final debtDeducted = (result['debt_deducted'] as num).toDouble();
    final cashRefund = (result['cash_refund'] as num).toDouble();
    final newDebt = (result['new_debt'] as num).toDouble();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.assignment_return, color: Colors.teal),
            SizedBox(width: 8),
            Text('Retur Berhasil Dicatat'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Barang Masuk Gudang: +$qty ${product['unit']} ${product['name']}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const Divider(),
            Text('Total Nilai Retur : ${_rp.format(totalRefund)}'),
            Text('Pemotongan Bon    : -${_rp.format(debtDeducted)}',
                style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
            if (cashRefund > 0)
              Text('Kelebihan (Tunai) : ${_rp.format(cashRefund)}',
                  style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold)),
            if (customer != null)
              Text('Sisa Bon Terbaru  : ${_rp.format(newDebt)}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          if (customer != null && (customer['phone'] ?? '').toString().isNotEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
              icon: const Icon(Icons.send),
              label: const Text('Kirim Bukti WA'),
              onPressed: () async {
                String cleanPhone = customer['phone'].toString().replaceAll(RegExp(r'[^0-9]'), '');
                if (cleanPhone.startsWith('0')) cleanPhone = '62${cleanPhone.substring(1)}';

                final msg = '*BUKTI RETUR MATERIAL - UD GELORA JAYA*\n'
                    'Pelanggan : ${customer['name']} (${customer['project_name'] ?? '-'})\n'
                    'Barang    : ${product['name']}\n'
                    'Jumlah    : $qty ${product['unit']}\n'
                    'Nilai Retur: ${_rp.format(totalRefund)}\n'
                    'Potong Bon : ${_rp.format(debtDeducted)}\n'
                    '*Sisa Bon Sekarang: ${_rp.format(newDebt)}*\n'
                    'Terima kasih.';
                final uri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(msg)}');
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Selesai')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentDebt = (_selectedCustomer?['total_debt'] as num?)?.toDouble() ?? 0.0;

    return AlertDialog(
      title: const Text('Retur Barang Sisa Proyek'),
      content: _loading
          ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    value: _selectedCustomerId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Pelanggan Proyek'),
                    items: _customers
                        .map((c) => DropdownMenuItem(
                              value: c['id'].toString(),
                              child: Text('${c['name']} (${c['project_name'] ?? 'Umum'})'),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedCustomerId = v),
                  ),
                  if (_selectedCustomer != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Sisa Bon Saat Ini: ${_rp.format(currentDebt)}',
                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _selectedProductId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Material yang Dikembalikan'),
                    items: _products
                        .map((p) => DropdownMenuItem(
                              value: p['id'].toString(),
                              child: Text('${p['name']} (${p['unit']})'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        _selectedProductId = v;
                        final prod = _selectedProduct;
                        if (prod != null) {
                          _priceCtrl.text = (prod['price_project'] ?? prod['price_retail'] ?? 0).toString();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _qtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Jumlah (${_selectedProduct?['unit'] ?? 'Unit'})',
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _priceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Harga Retur / Satuan'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan Kondisi (mis: Sisa proyek utuh)',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total Nilai Retur: ${_rp.format(_totalReturn)}',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        const Text('• Otomatis menambah stok GUDANG', style: TextStyle(fontSize: 12)),
                        const Text('• Otomatis memotong saldo BON pelanggan', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.teal.shade700),
          onPressed: _submitting ? null : _submitReturn,
          icon: const Icon(Icons.check),
          label: const Text('Proses Retur'),
        ),
      ],
    );
  }
}
