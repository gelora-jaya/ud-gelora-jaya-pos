import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/print_service.dart';
import '../services/whatsapp_service.dart';

typedef JsonMap = Map<String, dynamic>;

class PosScreen extends StatefulWidget {
  final JsonMap profile;
  const PosScreen({super.key, required this.profile});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _supabase = Supabase.instance.client;
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  final _searchCtrl = TextEditingController();
  final _walkinNameCtrl = TextEditingController(text: 'Pembeli Umum');
  final _walkinPhoneCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');

  List<JsonMap> _products = [];
  List<JsonMap> _customers = [];
  final List<JsonMap> _cart = [];

  String _priceTier = 'retail';
  String _paymentMethod = 'tunai';
  String? _selectedCustomerId;
  DateTime _dueDate = DateTime.now().add(const Duration(days: 14));
  bool _showCamera = false;
  bool _submitting = false;

  bool get _isOwner => widget.profile['role'] == 'owner';

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final prodData = await _supabase.from('products').select().order('name').limit(100);
    final custData = await _supabase.from('customers').select().order('name');
    if (mounted) {
      setState(() {
        _products = List<JsonMap>.from(prodData);
        _customers = List<JsonMap>.from(custData);
      });
    }
  }

  double _getTierPrice(JsonMap p) {
    if (_priceTier == 'contractor') return (p['price_contractor'] as num).toDouble();
    if (_priceTier == 'project') return (p['price_project'] as num).toDouble();
    return (p['price_retail'] as num).toDouble();
  }

  void _addToCart(JsonMap product) {
    final idx = _cart.indexWhere((c) => c['product_id'] == product['id'] && c['source_location'] == 'display');
    final price = _getTierPrice(product);
    setState(() {
      if (idx >= 0) {
        _cart[idx]['qty'] = (_cart[idx]['qty'] as double) + 1;
        _cart[idx]['subtotal'] = (_cart[idx]['qty'] as double) * (_cart[idx]['sell_price'] as double);
      } else {
        _cart.add({
          'product_id': product['id'],
          'product_name': product['name'],
          'unit': product['unit'],
          'source_location': 'display',
          'qty': 1.0,
          'cost_price_snapshot': (product['cost_price'] as num).toDouble(),
          'sell_price': price,
          'subtotal': price,
        });
      }
      _syncPaidAmount();
    });
  }

  void _recalculateTierPrices() {
    setState(() {
      for (var item in _cart) {
        final prod = _products.firstWhere((p) => p['id'] == item['product_id'], orElse: () => {});
        if (prod.isNotEmpty) {
          final newPrice = _getTierPrice(prod);
          item['sell_price'] = newPrice;
          item['subtotal'] = (item['qty'] as double) * newPrice;
        }
      }
      _syncPaidAmount();
    });
  }

  double get _subtotal => _cart.fold(0.0, (sum, item) => sum + (item['subtotal'] as double));
  double get _discount => double.tryParse(_discountCtrl.text) ?? 0.0;
  double get _grandTotal => (_subtotal - _discount).clamp(0, double.infinity);

  void _syncPaidAmount() {
    if (_paymentMethod != 'bon_piutang') {
      _paidCtrl.text = _grandTotal.toStringAsFixed(0);
    }
  }

  Future<void> _processCheckout() async {
    if (_cart.isEmpty) return;
    if (_paymentMethod == 'bon_piutang' && _selectedCustomerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih Pelanggan Proyek terlebih dahulu untuk transaksi Bon Piutang!'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final paid = _paymentMethod == 'bon_piutang' ? (double.tryParse(_paidCtrl.text) ?? 0.0) : _grandTotal;
      final remainingDebt = (_grandTotal - paid).clamp(0.0, double.infinity);
      final invoiceNo = 'INV-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}';

      String customerName = _walkinNameCtrl.text.trim().isEmpty ? 'Pembeli Umum' : _walkinNameCtrl.text.trim();
      String customerPhone = _walkinPhoneCtrl.text.trim();
      String defaultAddress = '';

      if (_selectedCustomerId != null) {
        final cust = _customers.firstWhere((c) => c['id'] == _selectedCustomerId);
        customerName = '${cust['name']}${cust['project_name'] != null ? ' (${cust['project_name']})' : ''}';
        customerPhone = cust['phone'] ?? '';
        defaultAddress = cust['address'] ?? (cust['project_name'] ?? '');

        if (remainingDebt > 0) {
          final limit = (cust['credit_limit'] as num?)?.toDouble() ?? 0.0;
          final currentDebt = (cust['total_debt'] as num?)?.toDouble() ?? 0.0;
          if (limit > 0 && (currentDebt + remainingDebt) > limit) {
            throw Exception('Melebihi limit kredit pelanggan proyek (${_rp.format(limit)}).');
          }
          await _supabase.from('customers').update({'total_debt': currentDebt + remainingDebt}).eq('id', _selectedCustomerId!);
        }
      }

      final saleRes = await _supabase.from('sales').insert({
        'invoice_number': invoiceNo,
        'customer_id': _selectedCustomerId,
        'customer_name_walkin': customerName,
        'customer_phone_walkin': customerPhone,
        'cashier_id': widget.profile['id'],
        'payment_method': _paymentMethod,
        'subtotal': _subtotal,
        'discount': _discount,
        'total_amount': _grandTotal,
        'paid_amount': paid,
        'remaining_debt': remainingDebt,
        'due_date': _paymentMethod == 'bon_piutang' ? DateFormat('yyyy-MM-dd').format(_dueDate) : null,
      }).select().single();

      final saleItemsPayload = _cart.map((item) => {
            'sale_id': saleRes['id'],
            'product_id': item['product_id'],
            'product_name': item['product_name'],
            'source_location': item['source_location'],
            'qty': item['qty'],
            'cost_price_snapshot': item['cost_price_snapshot'],
            'sell_price': item['sell_price'],
            'subtotal': item['subtotal'],
          }).toList();

      await _supabase.from('sale_items').insert(saleItemsPayload);

      final itemsSnapshot = List<JsonMap>.from(_cart);
      final totalSnapshot = _grandTotal;
      setState(() {
        _cart.clear();
        _discountCtrl.text = '0';
        _paidCtrl.text = '0';
      });
      await _loadInitialData();

      if (mounted) {
        _showPostSaleDialog(
          invoiceNo: invoiceNo,
          customerName: customerName,
          customerPhone: customerPhone,
          defaultAddress: defaultAddress,
          items: itemsSnapshot,
          total: totalSnapshot,
          paid: paid,
          remainingDebt: remainingDebt,
          paymentMethod: _paymentMethod,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Transaksi Gagal: $e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showPostSaleDialog({
    required String invoiceNo,
    required String customerName,
    required String customerPhone,
    required String defaultAddress,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    required String paymentMethod,
  }) {
    final phoneCtrl = TextEditingController(text: customerPhone);
    final addressCtrl = TextEditingController(text: defaultAddress);
    final driverCtrl = TextEditingController();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green),
            SizedBox(width: 8),
            Text('Transaksi Berhasil!'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('No. Faktur: $invoiceNo', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('Total: ${_rp.format(total)}'),
              if (remainingDebt > 0)
                Text('Sisa Bon Proyek: ${_rp.format(remainingDebt)}', style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Nomor WhatsApp Pembeli', hintText: '0812xxxx'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(labelText: 'Alamat Kirim Proyek (Untuk Surat Jalan)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: driverCtrl,
                decoration: const InputDecoration(labelText: 'Nama Sopir / Plat Kendaraan (Opsional)'),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            icon: const Icon(Icons.receipt),
            label: const Text('Struk 80mm'),
            onPressed: () => PrintService.printInvoice(
              invoiceNo: invoiceNo,
              customerName: customerName,
              items: items,
              total: total,
              paid: paid,
              remainingDebt: remainingDebt,
              isThermal80: true,
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Faktur A4'),
            onPressed: () => PrintService.printInvoice(
              invoiceNo: invoiceNo,
              customerName: customerName,
              items: items,
              total: total,
              paid: paid,
              remainingDebt: remainingDebt,
              isThermal80: false,
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.local_shipping),
            label: const Text('Surat Jalan'),
            onPressed: () => PrintService.printDeliveryNote(
              invoiceNo: invoiceNo,
              customerName: customerName,
              deliveryAddress: addressCtrl.text.trim(),
              driverOrPlate: driverCtrl.text.trim(),
              items: items,
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
            icon: const Icon(Icons.send),
            label: const Text('Kirim WA'),
            onPressed: () {
              if (phoneCtrl.text.trim().isNotEmpty) {
                WhatsAppService.sendInvoice(
                  phone: phoneCtrl.text.trim(),
                  invoiceNo: invoiceNo,
                  customerName: customerName,
                  items: items,
                  total: total,
                  paid: paid,
                  remainingDebt: remainingDebt,
                  paymentMethod: paymentMethod,
                );
              }
            },
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Selesai')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.toLowerCase();
    final filtered = _products.where((p) {
      return p['name'].toString().toLowerCase().contains(query) || p['barcode'].toString().toLowerCase().contains(query);
    }).toList();

    final isWide = MediaQuery.of(context).size.width >= 900;

    final catalogPanel = Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                decoration: const InputDecoration(hintText: 'Cari barang / scan barcode...', prefixIcon: Icon(Icons.search)),
                onChanged: (_) => setState(() {}),
                onSubmitted: (val) {
                  final exact = _products.where((p) => p['barcode'].toString().toLowerCase() == val.trim().toLowerCase()).toList();
                  if (exact.isNotEmpty) {
                    _addToCart(exact.first);
                    _searchCtrl.clear();
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: () => setState(() => _showCamera = !_showCamera),
              icon: Icon(_showCamera ? Icons.close : Icons.qr_code_scanner),
            ),
          ],
        ),
        if (_showCamera)
          SizedBox(
            height: 150,
            child: MobileScanner(
              onDetect: (cap) {
                final code = cap.barcodes.isNotEmpty ? cap.barcodes.first.rawValue : null;
                if (code != null) {
                  final match = _products.where((p) => p['barcode'] == code).toList();
                  if (match.isNotEmpty) {
                    _addToCart(match.first);
                    setState(() => _showCamera = false);
                  }
                }
              },
            ),
          ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'retail', label: Text('Harga Eceran')),
            ButtonSegment(value: 'contractor', label: Text('Harga Tukang')),
            ButtonSegment(value: 'project', label: Text('Harga Proyek')),
          ],
          selected: {_priceTier},
          onSelectionChanged: (s) {
            _priceTier = s.first;
            _recalculateTierPrices();
          },
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: filtered.length,
            itemBuilder: (ctx, i) {
              final p = filtered[i];
              return ListTile(
                dense: true,
                title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Display: ${p['stock_display']} | Gudang: ${p['stock_warehouse']} ${p['unit']}'),
                trailing: FilledButton.tonal(
                  onPressed: () => _addToCart(p),
                  child: Text('+ ${_rp.format(_getTierPrice(p))}'),
                ),
              );
            },
          ),
        ),
      ],
    );

    final cartPanel = Column(
      children: [
        DropdownButtonFormField<String>(
          value: _paymentMethod,
          decoration: const InputDecoration(labelText: 'Metode Pembayaran'),
          items: const [
            DropdownMenuItem(value: 'tunai', child: Text('Tunai (Cash)')),
            DropdownMenuItem(value: 'transfer', child: Text('Transfer Bank / QRIS')),
            DropdownMenuItem(value: 'bon_piutang', child: Text('Bon Piutang Pelanggan Proyek')),
          ],
          onChanged: (val) {
            setState(() {
              _paymentMethod = val!;
              if (_paymentMethod == 'bon_piutang') {
                _paidCtrl.text = '0';
              } else {
                _syncPaidAmount();
              }
            });
          },
        ),
        const SizedBox(height: 8),
        if (_paymentMethod == 'bon_piutang') ...[
          DropdownButtonFormField<String>(
            value: _selectedCustomerId,
            decoration: const InputDecoration(labelText: 'Pilih Pelanggan Proyek'),
            items: _customers
                .map((c) => DropdownMenuItem(
                      value: c['id'].toString(),
                      child: Text('${c['name']} - ${c['project_name'] ?? 'Umum'}'),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _selectedCustomerId = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _paidCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'DP / Dibayar Awal (Rp)'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text('Tempo: ${DateFormat('dd/MM/yy').format(_dueDate)}'),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _dueDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _dueDate = picked);
                },
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _walkinNameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Pembeli'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _walkinPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'No. WA (Opsional)'),
                ),
              ),
            ],
          ),
        ],
        const Divider(),
        Expanded(
          child: _cart.isEmpty
              ? const Center(child: Text('Keranjang belanja kosong'))
              : ListView.builder(
                  itemCount: _cart.length,
                  itemBuilder: (ctx, idx) {
                    final item = _cart[idx];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(item['product_name'], style: const TextStyle(fontWeight: FontWeight.bold))),
                                IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                  onPressed: () => setState(() {
                                    _cart.removeAt(idx);
                                    _syncPaidAmount();
                                  }),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                DropdownButton<String>(
                                  value: item['source_location'],
                                  items: const [
                                    DropdownMenuItem(value: 'display', child: Text('Dari Display')),
                                    DropdownMenuItem(value: 'gudang', child: Text('Dari Gudang')),
                                  ],
                                  onChanged: (loc) => setState(() => item['source_location'] = loc),
                                ),
                                const Spacer(),
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () {
                                    setState(() {
                                      if (item['qty'] > 1) {
                                        item['qty'] -= 1;
                                        item['subtotal'] = item['qty'] * item['sell_price'];
                                      } else {
                                        _cart.removeAt(idx);
                                      }
                                      _syncPaidAmount();
                                    });
                                  },
                                ),
                                Text('${item['qty']} ${item['unit']}'),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () {
                                    setState(() {
                                      item['qty'] += 1;
                                      item['subtotal'] = item['qty'] * item['sell_price'];
                                      _syncPaidAmount();
                                    });
                                  },
                                ),
                                Text(_rp.format(item['subtotal']), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_isOwner)
          TextField(
            controller: _discountCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Diskon Khusus Owner (Rp)'),
            onChanged: (_) => setState(() => _syncPaidAmount()),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1E3A8A)),
            onPressed: _submitting ? null : _processCheckout,
            icon: const Icon(Icons.check_circle),
            label: Text('PROSES TRANSAKSI • ${_rp.format(_grandTotal)}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ),
      ],
    );

    if (isWide) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(flex: 5, child: catalogPanel),
            const VerticalDivider(width: 24),
            Expanded(flex: 5, child: cartPanel),
          ],
        ),
      );
    }

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            tabs: [
              const Tab(text: 'Pilih Barang'),
              Tab(text: 'Keranjang (${_cart.length})'),
            ],
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: TabBarView(children: [catalogPanel, cartPanel]),
            ),
          ),
        ],
      ),
    );
  }
}
