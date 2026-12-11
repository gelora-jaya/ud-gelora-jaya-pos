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
  List<JsonMap> _supplierReturns = [];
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
    List<JsonMap> rets = _supplierReturns;
    try {
      final sData = await _supabase.from('suppliers').select().order('name');
      supp = List<JsonMap>.from(sData);
    } catch (_) {}
    try {
      final rData = await _supabase
          .from('supplier_returns')
          .select()
          .order('created_at', ascending: false)
          .limit(50);
      rets = List<JsonMap>.from(rData);
    } catch (_) {}

    if (mounted) {
      setState(() {
        _products = prod;
        _suppliers = supp;
        _supplierReturns = rets;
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

  void _showEditPriceDialog(JsonMap product) {
    final nameCtrl = TextEditingController(text: product['name'].toString());
    final unitCtrl = TextEditingController(text: product['unit'].toString());
    final costCtrl = TextEditingController(text: (product['cost_price'] as num).toStringAsFixed(0));
    final retailCtrl = TextEditingController(text: (product['price_retail'] as num).toStringAsFixed(0));
    final contractorCtrl = TextEditingController(text: (product['price_contractor'] as num).toStringAsFixed(0));
    final projectCtrl = TextEditingController(text: (product['price_project'] as num).toStringAsFixed(0));

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ubah Harga & Info Barang'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sisa Stok: ${product['stock_display']} Display + ${product['stock_warehouse']} Gudang ${product['unit']}',
                style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
              ),
              const SizedBox(height: 10),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Barang')),
              const SizedBox(height: 8),
              TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Satuan')),
              if (_isOwner) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: costCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga Modal / HPP Baru (Rp)'),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: retailCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Harga Jual Eceran (Rp)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contractorCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Harga Tukang (Rp)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: projectCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Harga Proyek (Rp)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () async {
              try {
                await _supabase.from('products').update({
                  'name': nameCtrl.text.trim(),
                  'unit': unitCtrl.text.trim(),
                  if (_isOwner) 'cost_price': double.tryParse(costCtrl.text) ?? product['cost_price'],
                  'price_retail': double.tryParse(retailCtrl.text) ?? product['price_retail'],
                  'price_contractor': double.tryParse(contractorCtrl.text) ?? product['price_contractor'],
                  'price_project': double.tryParse(projectCtrl.text) ?? product['price_project'],
                }).eq('id', product['id']);

                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Harga barang berhasil diperbarui!'), backgroundColor: Colors.green),
                  );
                }
                _loadAll(silent: true);
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Gagal memperbarui harga: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Simpan Perubahan'),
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
    if (_products.isEmpty) return;
    String? selectedSupplierId = _suppliers.isNotEmpty ? _suppliers.first['id'].toString() : null;
    String? selectedProductId = _products.first['id'].toString();
    final qtyCtrl = TextEditingController(text: '10');
    final buyPriceCtrl = TextEditingController(text: (_products.first['cost_price'] as num).toStringAsFixed(0));
    final retailCtrl = TextEditingController(text: (_products.first['price_retail'] as num).toStringAsFixed(0));
    final contractorCtrl = TextEditingController(text: (_products.first['price_contractor'] as num).toStringAsFixed(0));
    final projectCtrl = TextEditingController(text: (_products.first['price_project'] as num).toStringAsFixed(0));
    final newSupplierCtrl = TextEditingController();
    bool useWeightedAvg = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final currentProd = _products.firstWhere((e) => e['id'].toString() == selectedProductId);
          final oldCost = (currentProd['cost_price'] as num).toDouble();
          final oldStock = ((currentProd['stock_display'] as num).toDouble()) + ((currentProd['stock_warehouse'] as num).toDouble());
          final incomingQty = double.tryParse(qtyCtrl.text) ?? 0;
          final newBuyPrice = double.tryParse(buyPriceCtrl.text) ?? oldCost;
          final isPriceIncreased = newBuyPrice > oldCost;

          final avgCost = (oldStock + incomingQty) > 0
              ? ((oldStock * oldCost) + (incomingQty * newBuyPrice)) / (oldStock + incomingQty)
              : newBuyPrice;

          return AlertDialog(
            title: const Text('Barang Masuk Supplier (Ke Gudang)'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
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
                    decoration: const InputDecoration(labelText: 'Atau Nama Supplier Baru (Opsional)'),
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
                        buyPriceCtrl.text = (prod['cost_price'] as num).toStringAsFixed(0);
                        retailCtrl.text = (prod['price_retail'] as num).toStringAsFixed(0);
                        contractorCtrl.text = (prod['price_contractor'] as num).toStringAsFixed(0);
                        projectCtrl.text = (prod['price_project'] as num).toStringAsFixed(0);
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDlg(() {}),
                    decoration: InputDecoration(labelText: 'Jumlah Masuk Gudang (${currentProd['unit']})'),
                  ),
                  if (_isOwner) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: buyPriceCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: 'Harga Beli Satuan Baru (Lama: ${_rp.format(oldCost)})',
                      ),
                    ),
                    if (isPriceIncreased) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade100,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '⚠️ Kenaikan Harga Terdeteksi (+${_rp.format(newBuyPrice - oldCost)})',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                            ),
                            Text(
                              'Sisa stok lama: ${oldStock.toStringAsFixed(0)} ${currentProd['unit']}. HPP Rata-rata gabungan: ${_rp.format(avgCost)}.',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Gunakan HPP Rata-rata Tertimbang', style: TextStyle(fontSize: 12)),
                              value: useWeightedAvg,
                              onChanged: (v) => setDlg(() => useWeightedAvg = v ?? true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: retailCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Sesuaikan Harga Eceran Baru (Rp)'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: contractorCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Sesuaikan Harga Tukang Baru (Rp)'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: projectCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Sesuaikan Harga Proyek Baru (Rp)'),
                      ),
                    ],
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
                  if (qty <= 0) return;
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

                  if (!offline && _isOwner && isPriceIncreased) {
                    try {
                      await _supabase.from('products').update({
                        'cost_price': useWeightedAvg ? avgCost.roundToDouble() : buyPrice,
                        'price_retail': double.tryParse(retailCtrl.text) ?? currentProd['price_retail'],
                        'price_contractor': double.tryParse(contractorCtrl.text) ?? currentProd['price_contractor'],
                        'price_project': double.tryParse(projectCtrl.text) ?? currentProd['price_project'],
                      }).eq('id', selectedProductId!);
                    } catch (_) {}
                  }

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
          );
        },
      ),
    );
  }

  void _showSupplierReturnDialog() {
    if (_products.isEmpty) return;
    String? selectedSupplierId = _suppliers.isNotEmpty ? _suppliers.first['id'].toString() : null;
    String? selectedProductId = _products.first['id'].toString();
    String sourceLocation = 'gudang';
    String settlementType = 'potong_tagihan';
    final customSupplierCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCostCtrl = TextEditingController(text: (_products.first['cost_price'] as num).toStringAsFixed(0));
    final reasonCtrl = TextEditingController(text: 'Barang rusak / cacat pabrik');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final prod = _products.firstWhere((e) => e['id'].toString() == selectedProductId);
          final availStock = sourceLocation == 'gudang'
              ? (prod['stock_warehouse'] as num).toDouble()
              : (prod['stock_display'] as num).toDouble();
          final qty = double.tryParse(qtyCtrl.text) ?? 0;
          final unitCost = double.tryParse(unitCostCtrl.text) ?? 0;
          final totalRefund = qty * unitCost;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.assignment_return, color: Colors.deepOrange),
                SizedBox(width: 8),
                Expanded(child: Text('Retur Barang ke Supplier')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_suppliers.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: selectedSupplierId,
                      decoration: const InputDecoration(labelText: 'Pilih Supplier Tujuan'),
                      items: _suppliers.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text(s['name']))).toList(),
                      onChanged: (v) => setDlg(() => selectedSupplierId = v),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: customSupplierCtrl,
                    decoration: const InputDecoration(labelText: 'Atau Ketik Nama Supplier (Opsional)'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: selectedProductId,
                    decoration: const InputDecoration(labelText: 'Barang yang Diretur'),
                    items: _products.map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text(p['name']))).toList(),
                    onChanged: (v) {
                      setDlg(() {
                        selectedProductId = v;
                        final p = _products.firstWhere((e) => e['id'].toString() == v);
                        unitCostCtrl.text = (p['cost_price'] as num).toStringAsFixed(0);
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: sourceLocation,
                    decoration: const InputDecoration(labelText: 'Ambil Stok Retur Dari'),
                    items: [
                      DropdownMenuItem(value: 'gudang', child: Text('Gudang (Tersedia: ${prod['stock_warehouse']} ${prod['unit']})')),
                      DropdownMenuItem(value: 'display', child: Text('Display Toko (Tersedia: ${prod['stock_display']} ${prod['unit']})')),
                    ],
                    onChanged: (v) => setDlg(() => sourceLocation = v!),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDlg(() {}),
                    decoration: InputDecoration(labelText: 'Jumlah Diretur (${prod['unit']})'),
                  ),
                  if (_isOwner) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: unitCostCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(() {}),
                      decoration: const InputDecoration(labelText: 'Nilai Harga Beli Satuan (Rp)'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Total Nilai Retur: ${_rp.format(totalRefund)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.deepOrange),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: settlementType,
                    decoration: const InputDecoration(labelText: 'Penyelesaian dari Supplier'),
                    items: const [
                      DropdownMenuItem(value: 'potong_tagihan', child: Text('Potong Tagihan / Nota Kredit')),
                      DropdownMenuItem(value: 'refund_tunai', child: Text('Pengembalian Dana Tunai / Transfer')),
                      DropdownMenuItem(value: 'tukar_barang', child: Text('Tukar Guling Barang Baru')),
                    ],
                    onChanged: (v) => setDlg(() => settlementType = v!),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(labelText: 'Alasan Retur'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.deepOrange),
                onPressed: () async {
                  if (qty <= 0 || qty > availStock) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Jumlah retur tidak valid (maksimal sesuai stok tersedia: $availStock ${prod['unit']}).'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  String supplierName = customSupplierCtrl.text.trim();
                  if (supplierName.isEmpty && selectedSupplierId != null) {
                    final s = _suppliers.firstWhere((e) => e['id'].toString() == selectedSupplierId, orElse: () => {});
                    supplierName = (s['name'] ?? 'Supplier').toString();
                  }
                  if (supplierName.isEmpty) supplierName = 'Supplier Umum';

                  try {
                    final newDisp = sourceLocation == 'display'
                        ? (prod['stock_display'] as num).toDouble() - qty
                        : (prod['stock_display'] as num).toDouble();
                    final newWh = sourceLocation == 'gudang'
                        ? (prod['stock_warehouse'] as num).toDouble() - qty
                        : (prod['stock_warehouse'] as num).toDouble();

                    await _supabase.from('products').update({
                      'stock_display': newDisp,
                      'stock_warehouse': newWh,
                    }).eq('id', prod['id']);

                    await _supabase.from('supplier_returns').insert({
                      'return_number': 'RET-SUP-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}',
                      'supplier_id': selectedSupplierId,
                      'supplier_name': supplierName,
                      'product_id': prod['id'],
                      'product_name': prod['name'],
                      'source_location': sourceLocation,
                      'qty': qty,
                      'unit_cost': unitCost,
                      'total_refund': totalRefund,
                      'settlement_type': settlementType,
                      'reason': reasonCtrl.text.trim(),
                      'created_by': widget.profile['id'],
                    });

                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Retur $qty ${prod['unit']} ${prod['name']} ke $supplierName berhasil dicatat!'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                    _loadAll(silent: true);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Gagal mencatat retur: $e'), backgroundColor: Colors.red),
                      );
                    }
                  }
                },
                child: const Text('Proses Retur'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showReturnHistorySheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.history, color: Colors.deepOrange),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Riwayat Retur Toko ke Supplier', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const Divider(),
            SizedBox(
              height: 360,
              child: _supplierReturns.isEmpty
                  ? const Center(child: Text('Belum ada riwayat retur barang ke supplier.'))
                  : ListView.builder(
                      itemCount: _supplierReturns.length,
                      itemBuilder: (_, i) {
                        final r = _supplierReturns[i];
                        final dt = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(r['created_at']).toLocal());
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text('${r['product_name']} (${r['qty']} unit)',
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              'Ke: ${r['supplier_name']} • ${r['settlement_type']}\n'
                              'Alasan: ${r['reason'] ?? '-'} • $dt',
                            ),
                            isThreeLine: true,
                            trailing: _isOwner
                                ? Text(_rp.format(r['total_refund']),
                                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.deepOrange))
                                : null,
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
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.deepOrange.shade700),
                  onPressed: _showSupplierReturnDialog,
                  icon: const Icon(Icons.assignment_return, size: 18),
                  label: const Text('Retur ke Supplier'),
                ),
                OutlinedButton.icon(
                  onPressed: _showReturnHistorySheet,
                  icon: const Icon(Icons.history, size: 18),
                  label: Text('Riwayat Retur (${_supplierReturns.length})'),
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
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 4),
                                Text(
                                  'Display: ${p['stock_display']} ${p['unit']}  |  Gudang: ${p['stock_warehouse']} ${p['unit']}',
                                  style: const TextStyle(fontSize: 13),
                                ),
                                if (_isOwner)
                                  Text(
                                    'HPP Modal: ${_rp.format(p['cost_price'])}  •  Eceran: ${_rp.format(p['price_retail'])}',
                                    style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade700),
                                  ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.swap_horiz, size: 16),
                                      label: const Text('Mutasi Stok'),
                                      onPressed: () => _showTransferStockDialog(p),
                                    ),
                                    if (_isOwner)
                                      OutlinedButton.icon(
                                        icon: const Icon(Icons.edit, size: 16),
                                        label: const Text('Ubah Harga'),
                                        onPressed: () => _showEditPriceDialog(p),
                                      ),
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
      ),
    );
  }
}
