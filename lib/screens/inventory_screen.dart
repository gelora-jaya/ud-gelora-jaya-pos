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
  List<JsonMap> _supplierPayables = [];
  List<JsonMap> _stockOpnames = [];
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

  String _fmtQty(num v) {
    final d = v.toDouble();
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  Future<void> _loadAll({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final prod = await SyncOfflineService.getProducts(limit: 300);
    List<JsonMap> supp = _suppliers;
    List<JsonMap> rets = _supplierReturns;
    List<JsonMap> pays = _supplierPayables;
    List<JsonMap> opnames = _stockOpnames;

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
    try {
      final pData = await _supabase
          .from('supplier_payables')
          .select()
          .order('due_date', ascending: true)
          .limit(80);
      pays = List<JsonMap>.from(pData);
    } catch (_) {}
    try {
      final oData = await _supabase
          .from('stock_opnames')
          .select()
          .order('created_at', ascending: false)
          .limit(80);
      opnames = List<JsonMap>.from(oData);
    } catch (_) {}

    if (mounted) {
      setState(() {
        _products = prod;
        _suppliers = supp;
        _supplierReturns = rets;
        _supplierPayables = pays;
        _stockOpnames = opnames;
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
              TextField(controller: unitCtrl, decoration: const InputDecoration(labelText: 'Satuan (Sak, Dus, Batang, Pcs, Kg, Meter)')),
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

  void _showUnpackUnitDialog(JsonMap initialBulkProduct) {
    if (_products.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat terlebih dahulu item satuan ecerannya sebelum memecah kemasan.')),
      );
      return;
    }

    String fromProductId = initialBulkProduct['id'].toString();
    String fromLocation = 'gudang';
    final otherProducts = _products.where((p) => p['id'].toString() != fromProductId).toList();
    String toProductId = otherProducts.first['id'].toString();
    final bulkQtyCtrl = TextEditingController(text: '1');
    final ratioCtrl = TextEditingController(text: '25');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final fromProd = _products.firstWhere((e) => e['id'].toString() == fromProductId);
          final toOptions = _products.where((e) => e['id'].toString() != fromProductId).toList();
          if (!toOptions.any((e) => e['id'].toString() == toProductId)) {
            toProductId = toOptions.first['id'].toString();
          }
          final toProd = _products.firstWhere((e) => e['id'].toString() == toProductId);

          final availBulk = fromLocation == 'gudang'
              ? (fromProd['stock_warehouse'] as num).toDouble()
              : (fromProd['stock_display'] as num).toDouble();
          final bulkQty = double.tryParse(bulkQtyCtrl.text) ?? 0;
          final ratio = double.tryParse(ratioCtrl.text) ?? 0;
          final resultRetailQty = bulkQty * ratio;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.call_split, color: Color(0xFF1E3A8A)),
                SizedBox(width: 8),
                Expanded(child: Text('Pecah Kemasan (Grosir → Eceran)')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Konversi stok kemasan besar (Dus/Karung/Roll) menjadi stok eceran di Display Toko (Kg/Meter/Pcs).',
                    style: TextStyle(fontSize: 12, color: Colors.black87),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: fromProductId,
                    decoration: const InputDecoration(labelText: 'Barang Kemasan Besar (Sumber)'),
                    items: _products
                        .map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text('${p['name']} (${p['unit']})')))
                        .toList(),
                    onChanged: (v) => setDlg(() => fromProductId = v!),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: fromLocation,
                    decoration: const InputDecoration(labelText: 'Ambil Kemasan Dari'),
                    items: [
                      DropdownMenuItem(value: 'gudang', child: Text('Gudang (Stok: ${_fmtQty(fromProd['stock_warehouse'])} ${fromProd['unit']})')),
                      DropdownMenuItem(value: 'display', child: Text('Display Toko (Stok: ${_fmtQty(fromProd['stock_display'])} ${fromProd['unit']})')),
                    ],
                    onChanged: (v) => setDlg(() => fromLocation = v!),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bulkQtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDlg(() {}),
                    decoration: InputDecoration(labelText: 'Jumlah Kemasan Dibuka (${fromProd['unit']})'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: toProductId,
                    decoration: const InputDecoration(labelText: 'Barang Satuan Eceran (Tujuan Display)'),
                    items: toOptions
                        .map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text('${p['name']} (${p['unit']})')))
                        .toList(),
                    onChanged: (v) => setDlg(() => toProductId = v!),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ratioCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDlg(() {}),
                    decoration: InputDecoration(
                      labelText: 'Isi per 1 ${fromProd['unit']} (dalam ${toProd['unit']})',
                      hintText: 'Contoh: 25 atau 100',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Hasil Konversi: -${_fmtQty(bulkQty)} ${fromProd['unit']} → +${_fmtQty(resultRetailQty)} ${toProd['unit']} (masuk ke Display Toko)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Color(0xFF1E3A8A)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
              FilledButton(
                onPressed: () async {
                  if (bulkQty <= 0 || ratio <= 0 || bulkQty > availBulk) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Jumlah kemasan tidak valid (tersedia: ${_fmtQty(availBulk)} ${fromProd['unit']}).'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  try {
                    final newFromDisp = fromLocation == 'display'
                        ? (fromProd['stock_display'] as num).toDouble() - bulkQty
                        : (fromProd['stock_display'] as num).toDouble();
                    final newFromWh = fromLocation == 'gudang'
                        ? (fromProd['stock_warehouse'] as num).toDouble() - bulkQty
                        : (fromProd['stock_warehouse'] as num).toDouble();
                    final newToDisp = (toProd['stock_display'] as num).toDouble() + resultRetailQty;

                    await _supabase.from('products').update({
                      'stock_display': newFromDisp,
                      'stock_warehouse': newFromWh,
                    }).eq('id', fromProd['id']);

                    await _supabase.from('products').update({
                      'stock_display': newToDisp,
                    }).eq('id', toProd['id']);

                    await _supabase.from('stock_conversions').insert({
                      'from_product_id': fromProd['id'],
                      'from_product_name': fromProd['name'],
                      'from_location': fromLocation,
                      'from_qty': bulkQty,
                      'to_product_id': toProd['id'],
                      'to_product_name': toProd['name'],
                      'to_qty': resultRetailQty,
                      'performed_by': widget.profile['id'],
                    });

                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Berhasil pecah ${_fmtQty(bulkQty)} ${fromProd['unit']} menjadi ${_fmtQty(resultRetailQty)} ${toProd['unit']}!'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                    _loadAll(silent: true);
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Gagal konversi satuan: $e'), backgroundColor: Colors.red),
                      );
                    }
                  }
                },
                child: const Text('Proses Konversi'),
              ),
            ],
          );
        },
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
    final dpPaidCtrl = TextEditingController(text: '0');

    bool useWeightedAvg = true;
    String supplierPayStatus = 'lunas';
    DateTime dueDate = DateTime.now().add(const Duration(days: 14));

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final currentProd = _products.firstWhere((e) => e['id'].toString() == selectedProductId);
          final oldCost = (currentProd['cost_price'] as num).toDouble();
          final oldStock = ((currentProd['stock_display'] as num).toDouble()) + ((currentProd['stock_warehouse'] as num).toDouble());
          final incomingQty = double.tryParse(qtyCtrl.text) ?? 0;
          final newBuyPrice = double.tryParse(buyPriceCtrl.text) ?? oldCost;
          final totalPurchase = incomingQty * newBuyPrice;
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
                    const SizedBox(height: 6),
                    Text(
                      'Total Tagihan Kulakan: ${_rp.format(totalPurchase)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A)),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: supplierPayStatus,
                      decoration: const InputDecoration(labelText: 'Status Pembayaran ke Supplier'),
                      items: const [
                        DropdownMenuItem(value: 'lunas', child: Text('Lunas (Tunai / Transfer)')),
                        DropdownMenuItem(value: 'tempo', child: Text('Hutang / Tempo Supplier')),
                      ],
                      onChanged: (v) => setDlg(() => supplierPayStatus = v!),
                    ),
                    if (supplierPayStatus == 'tempo') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: dpPaidCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'DP / Dibayar Awal ke Supplier (Rp)'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.event, size: 18),
                        label: Text('Jatuh Tempo: ${DateFormat('dd MMM yyyy').format(dueDate)}'),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: dueDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) setDlg(() => dueDate = picked);
                        },
                      ),
                    ],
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
                  final poNumber = 'PO-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}';

                  final offline = await SyncOfflineService.runOrQueue('supplier_purchase', {
                    'po_number': poNumber,
                    'supplier_id': selectedSupplierId,
                    'new_supplier_name': newSupplierCtrl.text.trim(),
                    'product_id': selectedProductId,
                    'qty': qty,
                    'buy_price': buyPrice,
                    'total_amount': total,
                    'created_by': widget.profile['id'],
                  });

                  if (!offline && _isOwner) {
                    if (isPriceIncreased) {
                      try {
                        await _supabase.from('products').update({
                          'cost_price': useWeightedAvg ? avgCost.roundToDouble() : buyPrice,
                          'price_retail': double.tryParse(retailCtrl.text) ?? currentProd['price_retail'],
                          'price_contractor': double.tryParse(contractorCtrl.text) ?? currentProd['price_contractor'],
                          'price_project': double.tryParse(projectCtrl.text) ?? currentProd['price_project'],
                        }).eq('id', selectedProductId!);
                      } catch (_) {}
                    }

                    if (supplierPayStatus == 'tempo') {
                      final dpPaid = double.tryParse(dpPaidCtrl.text) ?? 0;
                      final remDebt = (total - dpPaid).clamp(0.0, double.infinity);
                      if (remDebt > 0) {
                        String suppName = newSupplierCtrl.text.trim();
                        if (suppName.isEmpty && selectedSupplierId != null) {
                          final s = _suppliers.firstWhere((e) => e['id'].toString() == selectedSupplierId, orElse: () => {});
                          suppName = (s['name'] ?? 'Supplier').toString();
                        }
                        if (suppName.isEmpty) suppName = 'Supplier Umum';

                        try {
                          await _supabase.from('supplier_payables').insert({
                            'po_number': poNumber,
                            'supplier_id': selectedSupplierId,
                            'supplier_name': suppName,
                            'product_name': currentProd['name'],
                            'qty': qty,
                            'total_amount': total,
                            'paid_amount': dpPaid,
                            'remaining_debt': remDebt,
                            'due_date': DateFormat('yyyy-MM-dd').format(dueDate),
                            'status': 'belum_lunas',
                            'created_by': widget.profile['id'],
                          });
                        } catch (_) {}
                      }
                    }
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

  void _showSupplierPayablesSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final unpaidList = _supplierPayables
              .where((p) => ((p['remaining_debt'] as num?)?.toDouble() ?? 0) > 0)
              .toList();
          final totalDebt = unpaidList.fold<double>(
              0, (sum, item) => sum + ((item['remaining_debt'] as num?)?.toDouble() ?? 0));

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet, color: Colors.indigo),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Hutang Jatuh Tempo ke Supplier', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Total Hutang Supplier Belum Lunas: ${_rp.format(totalDebt)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.indigo),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 360,
                  child: unpaidList.isEmpty
                      ? const Center(child: Text('Tidak ada hutang tempo ke supplier saat ini.'))
                      : ListView.builder(
                          itemCount: unpaidList.length,
                          itemBuilder: (_, i) {
                            final item = unpaidList[i];
                            final rem = (item['remaining_debt'] as num).toDouble();
                            final dueStr = (item['due_date'] ?? '').toString();
                            DateTime? dueDt = dueStr.isNotEmpty ? DateTime.tryParse(dueStr) : null;
                            final isOverdue = dueDt != null && dueDt.isBefore(DateTime.now());

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text('${item['supplier_name']} • ${item['product_name']}',
                                    style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  'Sisa Hutang: ${_rp.format(rem)}\n'
                                  'Jatuh Tempo: ${dueDt != null ? DateFormat('dd MMM yyyy').format(dueDt) : '-'}${isOverdue ? ' (LEWAT TEMPO!)' : ''}',
                                  style: TextStyle(color: isOverdue ? Colors.red.shade700 : Colors.black87),
                                ),
                                isThreeLine: true,
                                trailing: FilledButton(
                                  onPressed: () async {
                                    final payCtrl = TextEditingController(text: rem.toStringAsFixed(0));
                                    final ok = await showDialog<bool>(
                                      context: context,
                                      builder: (dCtx) => AlertDialog(
                                        title: Text('Bayar Hutang: ${item['supplier_name']}'),
                                        content: TextField(
                                          controller: payCtrl,
                                          keyboardType: TextInputType.number,
                                          decoration: const InputDecoration(labelText: 'Nominal Pembayaran (Rp)'),
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Batal')),
                                          FilledButton(onPressed: () => Navigator.pop(dCtx, true), child: const Text('Bayar')),
                                        ],
                                      ),
                                    );
                                    if (ok == true) {
                                      final payAmt = double.tryParse(payCtrl.text) ?? 0;
                                      if (payAmt > 0) {
                                        final newPaid = ((item['paid_amount'] as num?)?.toDouble() ?? 0) + payAmt;
                                        final newRem = (rem - payAmt).clamp(0.0, double.infinity);
                                        await _supabase.from('supplier_payables').update({
                                          'paid_amount': newPaid,
                                          'remaining_debt': newRem,
                                          'status': newRem <= 0 ? 'lunas' : 'belum_lunas',
                                        }).eq('id', item['id']);
                                        await _loadAll(silent: true);
                                        setSheet(() {});
                                      }
                                    }
                                  },
                                  child: const Text('Bayar'),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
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
                      DropdownMenuItem(value: 'potong_tagihan', child: Text('Potong Hutang / Nota Kredit')),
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

                    // Jika potong tagihan & supplier punya hutang belum lunas, otomatis kurangi hutang supplier
                    if (settlementType == 'potong_tagihan' && totalRefund > 0) {
                      final matchingPayables = _supplierPayables.where((p) {
                        final rem = (p['remaining_debt'] as num?)?.toDouble() ?? 0;
                        final sameId = selectedSupplierId != null && p['supplier_id']?.toString() == selectedSupplierId;
                        final sameName = p['supplier_name'].toString().toLowerCase() == supplierName.toLowerCase();
                        return rem > 0 && (sameId || sameName);
                      }).toList();

                      double refundPool = totalRefund;
                      for (var p in matchingPayables) {
                        if (refundPool <= 0) break;
                        final rem = (p['remaining_debt'] as num).toDouble();
                        final cut = refundPool >= rem ? rem : refundPool;
                        final newRem = (rem - cut).clamp(0.0, double.infinity);
                        await _supabase.from('supplier_payables').update({
                          'remaining_debt': newRem,
                          'status': newRem <= 0 ? 'lunas' : 'belum_lunas',
                        }).eq('id', p['id']);
                        refundPool -= cut;
                      }
                    }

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

  void _showStockOpnameSheet() {
    final Map<String, TextEditingController> dispCtrls = {};
    final Map<String, TextEditingController> whCtrls = {};

    for (var p in _products) {
      final id = p['id'].toString();
      dispCtrls[id] = TextEditingController();
      whCtrls[id] = TextEditingController();
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
            left: 16,
            right: 16,
            top: 14,
          ),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.82,
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.fact_check, color: Color(0xFF1E3A8A)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Stock Opname (Blind Count)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const TabBar(
                  tabs: [
                    Tab(text: '1. Input Hitung Fisik'),
                    Tab(text: '2. Audit Selisih (Owner)'),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: TabBarView(
                    children: [
                      // TAB 1: Blind Count (Stok sistem disembunyikan agar hitungan fisik jujur)
                      Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Mode Blind Count: Angka stok sistem disembunyikan. Isi jumlah fisik asli di rak Display & Gudang (kosongkan barang yang belum dihitung).',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: ListView.builder(
                              itemCount: _products.length,
                              itemBuilder: (_, i) {
                                final p = _products[i];
                                final id = p['id'].toString();
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${p['name']} (${p['unit']})',
                                            style: const TextStyle(fontWeight: FontWeight.bold)),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextField(
                                                controller: dispCtrls[id],
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                decoration: const InputDecoration(
                                                  labelText: 'Fisik Display',
                                                  isDense: true,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: TextField(
                                                controller: whCtrls[id],
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                decoration: const InputDecoration(
                                                  labelText: 'Fisik Gudang',
                                                  isDense: true,
                                                ),
                                              ),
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
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: FilledButton.icon(
                              icon: const Icon(Icons.save),
                              label: const Text('Kirim Hasil Hitung Fisik'),
                              onPressed: () async {
                                final List<JsonMap> rows = [];
                                for (var p in _products) {
                                  final id = p['id'].toString();
                                  final dTxt = dispCtrls[id]!.text.trim();
                                  final wTxt = whCtrls[id]!.text.trim();
                                  if (dTxt.isEmpty && wTxt.isEmpty) continue;

                                  final sysDisp = (p['stock_display'] as num).toDouble();
                                  final sysWh = (p['stock_warehouse'] as num).toDouble();
                                  final actDisp = dTxt.isNotEmpty ? (double.tryParse(dTxt) ?? sysDisp) : sysDisp;
                                  final actWh = wTxt.isNotEmpty ? (double.tryParse(wTxt) ?? sysWh) : sysWh;

                                  rows.add({
                                    'product_id': p['id'],
                                    'product_name': p['name'],
                                    'unit': p['unit'],
                                    'cost_price': (p['cost_price'] as num).toDouble(),
                                    'system_display': sysDisp,
                                    'system_warehouse': sysWh,
                                    'actual_display': actDisp,
                                    'actual_warehouse': actWh,
                                    'diff_display': actDisp - sysDisp,
                                    'diff_warehouse': actWh - sysWh,
                                    'status': 'pending',
                                    'counted_by': widget.profile['id'],
                                    'counted_by_name': widget.profile['full_name'] ?? 'Pegawai',
                                  });
                                }

                                if (rows.isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Isi minimal satu angka fisik barang terlebih dahulu.')),
                                  );
                                  return;
                                }

                                await _supabase.from('stock_opnames').insert(rows);
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('${rows.length} item Stock Opname terkirim ke laporan audit Owner!'),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                }
                                _loadAll(silent: true);
                              },
                            ),
                          ),
                        ],
                      ),
                      // TAB 2: Hasil Audit Selisih khusus Owner
                      !_isOwner
                          ? const Center(child: Text('Hanya akun Owner yang dapat membuka hasil selisih Stock Opname.'))
                          : _stockOpnames.isEmpty
                              ? const Center(child: Text('Belum ada laporan hasil Stock Opname.'))
                              : ListView.builder(
                                  itemCount: _stockOpnames.length,
                                  itemBuilder: (_, i) {
                                    final op = _stockOpnames[i];
                                    final diffD = (op['diff_display'] as num).toDouble();
                                    final diffW = (op['diff_warehouse'] as num).toDouble();
                                    final totalDiff = diffD + diffW;
                                    final diffValue = totalDiff * ((op['cost_price'] as num?)?.toDouble() ?? 0);
                                    final isApplied = op['status'] == 'applied';
                                    final dt = DateFormat('dd/MM HH:mm').format(DateTime.parse(op['created_at']).toLocal());

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text('${op['product_name']}',
                                                      style: const TextStyle(fontWeight: FontWeight.bold)),
                                                ),
                                                Text(
                                                  totalDiff == 0
                                                      ? 'COCOK (0)'
                                                      : '${totalDiff > 0 ? '+' : ''}${_fmtQty(totalDiff)} ${op['unit']}',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: totalDiff == 0
                                                        ? Colors.green
                                                        : (totalDiff < 0 ? Colors.red : Colors.blue),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Display: Sistem ${_fmtQty(op['system_display'])} → Fisik ${_fmtQty(op['actual_display'])}\n'
                                              'Gudang : Sistem ${_fmtQty(op['system_warehouse'])} → Fisik ${_fmtQty(op['actual_warehouse'])}\n'
                                              'Oleh: ${op['counted_by_name'] ?? '-'} ($dt) • Selisih Nilai: ${_rp.format(diffValue)}',
                                              style: const TextStyle(fontSize: 12),
                                            ),
                                            const SizedBox(height: 6),
                                            if (isApplied)
                                              const Text('✓ Stok sistem sudah disesuaikan',
                                                  style: TextStyle(fontSize: 12, color: Colors.green, fontWeight: FontWeight.bold))
                                            else
                                              Align(
                                                alignment: Alignment.centerRight,
                                                child: FilledButton.tonal(
                                                  onPressed: () async {
                                                    await _supabase.from('products').update({
                                                      'stock_display': op['actual_display'],
                                                      'stock_warehouse': op['actual_warehouse'],
                                                    }).eq('id', op['product_id']);
                                                    await _supabase.from('stock_opnames').update({
                                                      'status': 'applied',
                                                    }).eq('id', op['id']);
                                                    if (ctx.mounted) Navigator.pop(ctx);
                                                    _loadAll(silent: true);
                                                  },
                                                  child: const Text('Sesuaikan Stok Sistem'),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unpaidSupplierCount = _supplierPayables
        .where((p) => ((p['remaining_debt'] as num?)?.toDouble() ?? 0) > 0)
        .length;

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
                  label: const Text('Barang Masuk'),
                ),
                if (_isOwner)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.indigo.shade700),
                    onPressed: _showSupplierPayablesSheet,
                    icon: const Icon(Icons.account_balance_wallet, size: 18),
                    label: Text('Hutang Supplier ($unpaidSupplierCount)'),
                  ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.deepOrange.shade700),
                  onPressed: _showSupplierReturnDialog,
                  icon: const Icon(Icons.assignment_return, size: 18),
                  label: const Text('Retur Supplier'),
                ),
                OutlinedButton.icon(
                  onPressed: _showStockOpnameSheet,
                  icon: const Icon(Icons.fact_check, size: 18),
                  label: const Text('Stock Opname'),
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
                                  'Display: ${_fmtQty(p['stock_display'])} ${p['unit']}  |  Gudang: ${_fmtQty(p['stock_warehouse'])} ${p['unit']}',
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
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.call_split, size: 16),
                                      label: const Text('Pecah Kemasan'),
                                      onPressed: () => _showUnpackUnitDialog(p),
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
