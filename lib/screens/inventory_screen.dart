import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/sync_offline_service.dart';

typedef JsonMap = Map<String, dynamic>;

class InventoryScreen extends StatefulWidget {
  final JsonMap profile;
  const InventoryScreen({super.key, required this.profile});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _supabase = Supabase.instance.client;
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  List<JsonMap> _products = [];
  List<JsonMap> _suppliers = [];
  bool _loading = true;

  bool get _isOwner => widget.profile['role'] == 'owner';

  @override
  void initState() {
    super.initState();
    _loadAll();
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    super.dispose();
  }

  void _onAutoSync() {
    _loadAll(silent: true);
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final prod = await SyncOfflineService.getProducts(limit: 300);
    List<JsonMap> supp = _suppliers;
    try {
      final sData = await _supabase.from('suppliers').select().order('name');
      supp = List<JsonMap>.from(sData);
    } catch (_) {}

    if (mounted) {
      setState(() {
        _products = prod;
        _suppliers = supp;
        _loading = false;
      });
    }
  }

  void _showAddProductDialog() {
    final nameCtrl = TextEditingController();
    final barcodeCtrl = TextEditingController(text: 'GJ-${100000 + Random().nextInt(899999)}');
    final unitCtrl = TextEditingController(text: 'Sak');
    final costCtrl = TextEditingController(text: '0');
    final retailCtrl = TextEditingController(text: '0');
    final contractorCtrl = TextEditingController(text: '0');
    final projectCtrl = TextEditingController(text: '0');
    final dispCtrl = TextEditingController(text: '0');
    final whCtrl = TextEditingController(text: '0');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tambah Barang Baru'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Barang (mis: Semen Gresik 40kg)')),
              const SizedBox(height: 8),
              TextField(controller: barcodeCtrl, decoration: const InputDecoration(labelText: 'Kode Barcode')),
              const SizedBox(height: 8),
              TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Satuan (Sak, Dus, Batang, Pcs, Kg)')),
              if (_isOwner) ...[
                const SizedBox(height: 8),
                TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga Modal / HPP (Rp)')),
              ],
              const SizedBox(height: 8),
              TextField(controller: retailCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga Jual Eceran (Rp)')),
              const SizedBox(height: 8),
              TextField(controller: contractorCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga Tukang (Rp)')),
              const SizedBox(height: 8),
              TextField(controller: projectCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga Proyek (Rp)')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: dispCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stok Display'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: whCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Stok Gudang'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () async {
              await _supabase.from('products').insert({
                'name': nameCtrl.text.trim(),
                'barcode': barcodeCtrl.text.trim(),
                'unit': unitCtrl.text.trim(),
                'cost_price': double.tryParse(costCtrl.text) ?? 0,
                'price_retail': double.tryParse(retailCtrl.text) ?? 0,
                'price_contractor': double.tryParse(contractorCtrl.text) ?? 0,
                'price_project': double.tryParse(projectCtrl.text) ?? 0,
                'stock_display': double.tryParse(dispCtrl.text) ?? 0,
                'stock_warehouse': double.tryParse(whCtrl.text) ?? 0,
              });
              if (ctx.mounted) Navigator.pop(ctx);
              _loadAll(silent: true);
            },
            child: const Text('Simpan Barang'),
          ),
        ],
      ),
    );
  }

  void _showTransferStockDialog(JsonMap product) {
    final qtyCtrl = TextEditingController(text: '1');
    String direction = 'gudang_to_display';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Mutasi Stok: ${product['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Display: ${product['stock_display']} | Gudang: ${product['stock_warehouse']} ${product['unit']}'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: direction,
                items: const [
                  DropdownMenuItem(value: 'gudang_to_display', child: Text('Gudang → Display Toko')),
                  DropdownMenuItem(value: 'display_to_gudang', child: Text('Display Toko → Gudang')),
                ],
                onChanged: (v) => setDlg(() => direction = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'Jumlah (${product['unit']})'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                final qty = double.tryParse(qtyCtrl.text) ?? 0;
                if (qty <= 0) return;

                double disp = (product['stock_display'] as num).toDouble();
                double wh = (product['stock_warehouse'] as num).toDouble();

                if (direction == 'gudang_to_display') {
                  wh -= qty;
                  disp += qty;
                } else {
                  disp -= qty;
                  wh += qty;
                }

                final offline = await SyncOfflineService.runOrQueue('stock_transfer', {
                  'product_id': product['id'],
                  'direction': direction,
                  'qty': qty,
                  'new_display': disp,
                  'new_warehouse': wh,
                  'performed_by': widget.profile['id'],
                });

                if (ctx.mounted) Navigator.pop(ctx);
                if (offline && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Offline: Mutasi stok disimpan & otomatis terkirim saat online.'), backgroundColor: Colors.orange),
                  );
                }
                _loadAll(silent: true);
              },
              child: const Text('Pindahkan Stok'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSupplierPurchaseDialog() {
    String? selectedSupplierId = _suppliers.isNotEmpty ? _suppliers.first['id'].toString() : null;
    String? selectedProductId = _products.isNotEmpty ? _products.first['id'].toString() : null;
    final qtyCtrl = TextEditingController(text: '10');
    final buyPriceCtrl = TextEditingController(
      text: _products.isNotEmpty ? _products.first['cost_price'].toString() : '0',
    );
    final newSupplierCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Barang Masuk dari Supplier (Ke Gudang)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_suppliers.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: selectedSupplierId,
                    decoration: const InputDecoration(labelText: 'Pilih Supplier'),
                    items: _suppliers.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text(s['name']))).toList(),
                    onChanged: (v) => setDlg(() => selectedSupplierId = v),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: newSupplierCtrl,
                  decoration: const InputDecoration(labelText: 'Atau Ketik Nama Supplier Baru (Opsional)'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedProductId,
                  decoration: const InputDecoration(labelText: 'Pilih Barang'),
                  items: _products.map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text(p['name']))).toList(),
                  onChanged: (v) {
                    setDlg(() {
                      selectedProductId = v;
                      final prod = _products.firstWhere((e) => e['id'].toString() == v);
                      buyPriceCtrl.text = prod['cost_price'].toString();
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah Masuk Gudang')),
                if (_isOwner) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: buyPriceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Harga Beli Satuan dari Supplier (Rp)'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                if (selectedProductId == null) return;
                final qty = double.tryParse(qtyCtrl.text) ?? 0;
                final buyPrice = double.tryParse(buyPriceCtrl.text) ?? 0;
                final total = qty * buyPrice;

                final offline = await SyncOfflineService.runOrQueue('supplier_purchase', {
                  'po_number': 'PO-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}',
                  'supplier_id': selectedSupplierId,
                  'new_supplier_name': newSupplierCtrl.text.trim(),
                  'product_id': selectedProductId,
                  'qty': qty,
                  'buy_price': buyPrice,
                  'total_amount': total,
                  'created_by': widget.profile['id'],
                });

                if (ctx.mounted) Navigator.pop(ctx);
                if (offline && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Offline: Barang masuk disimpan & otomatis terkirim saat online.'), backgroundColor: Colors.orange),
                  );
                }
                _loadAll(silent: true);
              },
              child: const Text('Simpan Barang Masuk'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _showAddProductDialog,
                  icon: const Icon(Icons.add_box, size: 18),
                  label: const Text('Barang Baru'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.teal.shade700),
                  onPressed: _showSupplierPurchaseDialog,
                  icon: const Icon(Icons.local_shipping, size: 18),
                  label: const Text('Barang Masuk Supplier'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: _products.length,
                      itemBuilder: (ctx, i) {
                        final p = _products[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              'Display: ${p['stock_display']} ${p['unit']}  |  Gudang: ${p['stock_warehouse']} ${p['unit']}'
                              '${_isOwner ? '\nHPP Modal: ${_rp.format(p['cost_price'])}' : ''}',
                            ),
                            isThreeLine: _isOwner,
                            trailing: OutlinedButton.icon(
                              icon: const Icon(Icons.swap_horiz, size: 16),
                              label: const Text('Mutasi'),
                              onPressed: () => _showTransferStockDialog(p),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
