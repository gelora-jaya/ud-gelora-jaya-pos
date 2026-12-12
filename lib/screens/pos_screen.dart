import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart' hide Barcode;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/print_service.dart';
import '../services/sync_offline_service.dart';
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
  final _walkinAddressCtrl = TextEditingController();
  final _walkinDriverCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');

  MobileScannerController? _scannerCtrl;
  List<JsonMap> _products = [];
  List<JsonMap> _customers = [];
  List<JsonMap> _buyerDirectory = [];
  final List<JsonMap> _cart = [];
  final Map<String, TextEditingController> _qtyControllers = {};

  String _priceTier = 'retail';
  String _paymentMethod = 'tunai';
  String? _selectedCustomerId;
  String? _matchedBuyerHint;
  bool _isSyncingBuyerFields = false;
  DateTime _dueDate = DateTime.now().add(const Duration(days: 14));
  bool _showCamera = false;
  bool _submitting = false;

  bool get _isOwner => widget.profile['role'] == 'owner';

  @override
  void initState() {
    super.initState();
    _loadInitialData();
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    _scannerCtrl?.dispose();
    for (var c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onAutoSync() {
    _loadInitialData();
  }

  void _togglePosCamera() {
    if (_showCamera) {
      _scannerCtrl?.dispose();
      _scannerCtrl = null;
      setState(() => _showCamera = false);
    } else {
      _scannerCtrl?.dispose();
      _scannerCtrl = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
        facing: CameraFacing.back,
        formats: const [
          BarcodeFormat.qrCode,
          BarcodeFormat.ean13,
          BarcodeFormat.ean8,
          BarcodeFormat.upcA,
          BarcodeFormat.upcE,
          BarcodeFormat.code128,
          BarcodeFormat.code39,
        ],
      );
      setState(() => _showCamera = true);
    }
  }

  String _normalizePhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('62')) {
      digits = '0${digits.substring(2)}';
    }
    return digits;
  }

  String _formatQtyText(double q) {
    return q % 1 == 0 ? q.toInt().toString() : q.toString();
  }

  TextEditingController _getQtyController(JsonMap item) {
    final uid = item['cart_uid'].toString();
    return _qtyControllers.putIfAbsent(
      uid,
      () => TextEditingController(text: _formatQtyText((item['qty'] as num).toDouble())),
    );
  }

  Future<void> _loadInitialData() async {
    final prodData = await SyncOfflineService.getProducts(limit: 250);
    final custData = await SyncOfflineService.getCustomers();

    final Map<String, JsonMap> directoryMap = {};
    for (var c in custData) {
      final name = (c['name'] ?? '').toString().trim();
      final phone = (c['phone'] ?? '').toString().trim();
      final addr = (c['address'] ?? c['project_name'] ?? '').toString().trim();
      if (name.isNotEmpty) {
        directoryMap[name.toLowerCase()] = {
          'name': name,
          'phone': phone,
          'address': addr,
        };
      }
    }

    try {
      final recentSales = await _supabase
          .from('sales')
          .select('customer_name_walkin, customer_phone_walkin, delivery_address')
          .order('created_at', ascending: false)
          .limit(150);

      for (var s in recentSales) {
        final rawName = (s['customer_name_walkin'] ?? '').toString().trim();
        final cleanName = rawName.contains(' (') ? rawName.split(' (').first.trim() : rawName;
        final phone = (s['customer_phone_walkin'] ?? '').toString().trim();
        final addr = (s['delivery_address'] ?? '').toString().trim();

        if (cleanName.isNotEmpty && cleanName.toLowerCase() != 'pembeli umum') {
          final key = cleanName.toLowerCase();
          if (!directoryMap.containsKey(key)) {
            directoryMap[key] = {'name': cleanName, 'phone': phone, 'address': addr};
          } else {
            if ((directoryMap[key]!['phone'] as String).isEmpty && phone.isNotEmpty) {
              directoryMap[key]!['phone'] = phone;
            }
            if ((directoryMap[key]!['address'] as String).isEmpty && addr.isNotEmpty) {
              directoryMap[key]!['address'] = addr;
            }
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _products = prodData;
        _customers = custData;
        _buyerDirectory = directoryMap.values.toList();
      });
    }
  }

  void _onWalkinNameChanged(String val) {
    if (_isSyncingBuyerFields) return;
    final q = val.trim().toLowerCase();
    if (q.isEmpty || q == 'pembeli umum') {
      if (_matchedBuyerHint != null) setState(() => _matchedBuyerHint = null);
      return;
    }

    final exact = _buyerDirectory.where((b) => b['name'].toString().toLowerCase() == q).toList();
    if (exact.isNotEmpty) {
      final found = exact.first;
      final foundPhone = (found['phone'] ?? '').toString();
      final foundAddr = (found['address'] ?? '').toString();
      _isSyncingBuyerFields = true;
      if (foundPhone.isNotEmpty) _walkinPhoneCtrl.text = foundPhone;
      if (foundAddr.isNotEmpty && _walkinAddressCtrl.text.trim().isEmpty) {
        _walkinAddressCtrl.text = foundAddr;
      }
      _isSyncingBuyerFields = false;
      setState(() {
        _matchedBuyerHint = 'Pelanggan lama terdeteksi: ${found['name']}${foundPhone.isNotEmpty ? ' ($foundPhone)' : ''}';
      });
    } else if (_matchedBuyerHint != null) {
      setState(() => _matchedBuyerHint = null);
    }
  }

  void _onWalkinPhoneChanged(String val) {
    if (_isSyncingBuyerFields) return;
    final normInput = _normalizePhone(val);
    if (normInput.length < 8) {
      if (_matchedBuyerHint != null) setState(() => _matchedBuyerHint = null);
      return;
    }

    final exact = _buyerDirectory.where((b) {
      final p = _normalizePhone((b['phone'] ?? '').toString());
      return p.isNotEmpty && p == normInput;
    }).toList();

    if (exact.isNotEmpty) {
      final found = exact.first;
      final foundName = (found['name'] ?? '').toString();
      final foundAddr = (found['address'] ?? '').toString();
      _isSyncingBuyerFields = true;
      if (foundName.isNotEmpty) _walkinNameCtrl.text = foundName;
      if (foundAddr.isNotEmpty && _walkinAddressCtrl.text.trim().isEmpty) {
        _walkinAddressCtrl.text = foundAddr;
      }
      _isSyncingBuyerFields = false;
      setState(() {
        _matchedBuyerHint = 'Nomor WA dikenali: $foundName (Nama terisi otomatis)';
      });
    } else if (_matchedBuyerHint != null) {
      setState(() => _matchedBuyerHint = null);
    }
  }

  void _showSavedBuyersPicker() {
    final filterCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = filterCtrl.text.toLowerCase();
          final matches = _buyerDirectory.where((b) {
            return b['name'].toString().toLowerCase().contains(q) ||
                b['phone'].toString().toLowerCase().contains(q);
          }).toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
              left: 16,
              right: 16,
              top: 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Pilih Pembeli / Pelanggan Tersimpan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                  controller: filterCtrl,
                  decoration: const InputDecoration(
                    hintText: 'Ketik nama atau nomor WA...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (_) => setSheet(() {}),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 260,
                  child: matches.isEmpty
                      ? const Center(child: Text('Belum ada riwayat pembeli yang cocok.'))
                      : ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (_, i) {
                            final b = matches[i];
                            return ListTile(
                              leading: const CircleAvatar(child: Icon(Icons.person)),
                              title: Text(b['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text('WA: ${b['phone'].toString().isEmpty ? '-' : b['phone']} • ${b['address'].toString().isEmpty ? 'Alamat -' : b['address']}'),
                              onTap: () {
                                _isSyncingBuyerFields = true;
                                _walkinNameCtrl.text = b['name'];
                                _walkinPhoneCtrl.text = b['phone'];
                                _walkinAddressCtrl.text = b['address'];
                                _isSyncingBuyerFields = false;
                                setState(() {
                                  _matchedBuyerHint = 'Dipilih: ${b['name']}';
                                });
                                Navigator.pop(ctx);
                              },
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

  Future<void> _upsertBuyerDirectory({
    required String name,
    required String phone,
    required String address,
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanAddr = address.trim();
    if (cleanName.isEmpty || cleanName.toLowerCase() == 'pembeli umum') return;

    try {
      final existingByName = await _supabase
          .from('customers')
          .select()
          .ilike('name', cleanName)
          .limit(1);

      if (existingByName.isNotEmpty) {
        final id = existingByName.first['id'];
        await _supabase.from('customers').update({
          if (cleanPhone.isNotEmpty) 'phone': cleanPhone,
          if (cleanAddr.isNotEmpty) 'address': cleanAddr,
        }).eq('id', id);
      } else if (cleanPhone.isNotEmpty) {
        final existingByPhone = await _supabase
            .from('customers')
            .select()
            .eq('phone', cleanPhone)
            .limit(1);
        if (existingByPhone.isNotEmpty) {
          final id = existingByPhone.first['id'];
          await _supabase.from('customers').update({
            'name': cleanName,
            if (cleanAddr.isNotEmpty) 'address': cleanAddr,
          }).eq('id', id);
        } else {
          await _supabase.from('customers').insert({
            'name': cleanName,
            'phone': cleanPhone,
            'address': cleanAddr,
            'credit_limit': 0,
            'total_debt': 0,
          });
        }
      }
    } catch (_) {}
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
        final newQty = (_cart[idx]['qty'] as double) + 1;
        _cart[idx]['qty'] = newQty;
        _cart[idx]['subtotal'] = newQty * (_cart[idx]['sell_price'] as double);
        _getQtyController(_cart[idx]).text = _formatQtyText(newQty);
      } else {
        final uid = '${product['id']}_${DateTime.now().microsecondsSinceEpoch}';
        final newItem = <String, dynamic>{
          'cart_uid': uid,
          'product_id': product['id'],
          'product_name': product['name'],
          'unit': product['unit'],
          'source_location': 'display',
          'qty': 1.0,
          'cost_price_snapshot': (product['cost_price'] as num).toDouble(),
          'sell_price': price,
          'subtotal': price,
        };
        _cart.add(newItem);
        _getQtyController(newItem);
      }
      _syncPaidAmount();
    });
  }

  void _updateItemQty(int idx, double newQty, {bool updateTextField = true}) {
    if (newQty <= 0) return;
    setState(() {
      _cart[idx]['qty'] = newQty;
      _cart[idx]['subtotal'] = newQty * (_cart[idx]['sell_price'] as double);
      if (updateTextField) {
        _getQtyController(_cart[idx]).text = _formatQtyText(newQty);
      }
      _syncPaidAmount();
    });
  }

  void _showEditCartItemPriceDialog(int idx) {
    if (!_isOwner) return;
    final item = _cart[idx];
    final priceCtrl = TextEditingController(text: (item['sell_price'] as num).toStringAsFixed(0));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ubah Harga: ${item['product_name']}'),
        content: TextField(
          controller: priceCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Harga Jual Satuan (Rp)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final newPrice = double.tryParse(priceCtrl.text) ?? 0;
              if (newPrice > 0) {
                setState(() {
                  _cart[idx]['sell_price'] = newPrice;
                  _cart[idx]['subtotal'] = (_cart[idx]['qty'] as double) * newPrice;
                  _syncPaidAmount();
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('Terapkan'),
          ),
        ],
      ),
    );
  }

  void _removeCartItem(int idx) {
    final uid = _cart[idx]['cart_uid'].toString();
    setState(() {
      _cart.removeAt(idx);
      _qtyControllers.remove(uid)?.dispose();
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

      String rawBuyerName = _walkinNameCtrl.text.trim().isEmpty ? 'Pembeli Umum' : _walkinNameCtrl.text.trim();
      String customerName = rawBuyerName;
      String customerPhone = _walkinPhoneCtrl.text.trim();
      String defaultAddress = _walkinAddressCtrl.text.trim();
      String defaultDriver = _walkinDriverCtrl.text.trim();

      if (_selectedCustomerId != null) {
        final cust = _customers.firstWhere((c) => c['id'] == _selectedCustomerId);
        rawBuyerName = cust['name'] ?? 'Pelanggan Proyek';
        customerName = '${cust['name']}${cust['project_name'] != null ? ' (${cust['project_name']})' : ''}';
        customerPhone = cust['phone'] ?? '';
        if (defaultAddress.isEmpty) {
          defaultAddress = cust['address'] ?? (cust['project_name'] ?? '');
        }

        if (remainingDebt > 0) {
          final limit = (cust['credit_limit'] as num?)?.toDouble() ?? 0.0;
          final currentDebt = (cust['total_debt'] as num?)?.toDouble() ?? 0.0;
          if (limit > 0 && (currentDebt + remainingDebt) > limit) {
            throw Exception('Melebihi limit kredit pelanggan proyek (${_rp.format(limit)}).');
          }
        }
      }

      final itemsSnapshot = List<JsonMap>.from(_cart);
      final totalSnapshot = _grandTotal;

      final queuedOffline = await SyncOfflineService.runOrQueue('pos_sale', {
        'customer_id': _selectedCustomerId,
        'remaining_debt': remainingDebt,
        'sale': {
          'invoice_number': invoiceNo,
          'customer_id': _selectedCustomerId,
          'customer_name_walkin': customerName,
          'customer_phone_walkin': customerPhone,
          'delivery_address': defaultAddress,
          'driver_info': defaultDriver,
          'cashier_id': widget.profile['id'],
          'payment_method': _paymentMethod,
          'subtotal': _subtotal,
          'discount': _discount,
          'total_amount': _grandTotal,
          'paid_amount': paid,
          'remaining_debt': remainingDebt,
          'due_date': _paymentMethod == 'bon_piutang' ? DateFormat('yyyy-MM-dd').format(_dueDate) : null,
        },
        'items': itemsSnapshot,
      });

      if (!queuedOffline && _selectedCustomerId == null) {
        await _upsertBuyerDirectory(name: rawBuyerName, phone: customerPhone, address: defaultAddress);
      }

      setState(() {
        _cart.clear();
        for (var c in _qtyControllers.values) {
          c.dispose();
        }
        _qtyControllers.clear();
        _discountCtrl.text = '0';
        _paidCtrl.text = '0';
        _walkinAddressCtrl.clear();
        _walkinDriverCtrl.clear();
        _matchedBuyerHint = null;
      });
      await _loadInitialData();

      if (mounted) {
        if (queuedOffline) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Internet mati: Transaksi disimpan di perangkat & otomatis dikirim saat internet aktif!'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        _showPostSaleSheet(
          invoiceNo: invoiceNo,
          rawBuyerName: rawBuyerName,
          customerName: customerName,
          customerPhone: customerPhone,
          defaultAddress: defaultAddress,
          defaultDriver: defaultDriver,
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

  void _showPostSaleSheet({
    required String invoiceNo,
    required String rawBuyerName,
    required String customerName,
    required String customerPhone,
    required String defaultAddress,
    required String defaultDriver,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    required String paymentMethod,
  }) {
    final phoneCtrl = TextEditingController(text: customerPhone);
    final addressCtrl = TextEditingController(text: defaultAddress);
    final driverCtrl = TextEditingController(text: defaultDriver);

    Future<void> persistPostSaleMeta() async {
      final p = phoneCtrl.text.trim();
      final a = addressCtrl.text.trim();
      final d = driverCtrl.text.trim();
      try {
        await _supabase.from('sales').update({
          'customer_phone_walkin': p,
          'delivery_address': a,
          'driver_info': d,
        }).eq('invoice_number', invoiceNo);

        await _upsertBuyerDirectory(name: rawBuyerName, phone: p, address: a);
        _loadInitialData();
      } catch (_) {}
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          left: 18,
          right: 18,
          top: 18,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Transaksi Berhasil!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        Text('$invoiceNo • ${_rp.format(total)}',
                            style: const TextStyle(fontSize: 13, color: Colors.black87)),
                      ],
                    ),
                  ),
                ],
              ),
              if (remainingDebt > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'Sisa Bon Proyek: ${_rp.format(remainingDebt)}',
                  style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                ),
              ],
              const Divider(height: 20),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nomor WhatsApp Pembeli',
                  hintText: '0812xxxx',
                  prefixIcon: Icon(Icons.phone_android),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: addressCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Alamat Kirim Pembeli / Proyek',
                  hintText: 'Contoh: Jl. Mastrip No. 12',
                  prefixIcon: Icon(Icons.location_on),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: driverCtrl,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Nama Sopir / Plat Kendaraan',
                  hintText: 'Contoh: Pak Slamet - P 8912 AB',
                  prefixIcon: Icon(Icons.local_shipping),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.receipt, size: 18),
                      label: const Text('Struk 80mm'),
                      onPressed: () async {
                        await persistPostSaleMeta();
                        await PrintService.printInvoice(
                          invoiceNo: invoiceNo,
                          customerName: customerName,
                          items: items,
                          total: total,
                          paid: paid,
                          remainingDebt: remainingDebt,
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
                        await persistPostSaleMeta();
                        await PrintService.printInvoice(
                          invoiceNo: invoiceNo,
                          customerName: customerName,
                          items: items,
                          total: total,
                          paid: paid,
                          remainingDebt: remainingDebt,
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
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.local_shipping, size: 18),
                      label: const Text('Surat Jalan'),
                      onPressed: () async {
                        await persistPostSaleMeta();
                        await PrintService.printDeliveryNote(
                          invoiceNo: invoiceNo,
                          customerName: customerName,
                          deliveryAddress: addressCtrl.text.trim(),
                          driverOrPlate: driverCtrl.text.trim(),
                          items: items,
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Kirim WA'),
                      onPressed: () async {
                        await persistPostSaleMeta();
                        if (phoneCtrl.text.trim().isNotEmpty) {
                          await WhatsAppService.sendInvoice(
                            phone: phoneCtrl.text.trim(),
                            invoiceNo: invoiceNo,
                            customerName: customerName,
                            items: items,
                            total: total,
                            paid: paid,
                            remainingDebt: remainingDebt,
                            paymentMethod: paymentMethod,
                            driverOrPlate: driverCtrl.text.trim(),
                            deliveryAddress: addressCtrl.text.trim(),
                          );
                        } else if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Isi Nomor WhatsApp Pembeli terlebih dahulu.')),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1E3A8A)),
                onPressed: () async {
                  await persistPostSaleMeta();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Selesai & Tutup'),
              ),
            ],
          ),
        ),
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
                decoration: const InputDecoration(hintText: 'Cari barang / scan QR & barcode...', prefixIcon: Icon(Icons.search)),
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
              style: IconButton.styleFrom(
                backgroundColor: _showCamera ? Colors.red : const Color(0xFF1E3A8A),
              ),
              onPressed: _togglePosCamera,
              icon: Icon(_showCamera ? Icons.close : Icons.qr_code_scanner),
            ),
          ],
        ),
        if (_showCamera && _scannerCtrl != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 200,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: _scannerCtrl,
                    onDetect: (cap) {
                      final raw = cap.barcodes.isNotEmpty ? cap.barcodes.first.rawValue : null;
                      if (raw != null && raw.trim().isNotEmpty) {
                        final code = raw.trim().toLowerCase();
                        final match = _products.where((p) {
                          return p['barcode'].toString().trim().toLowerCase() == code ||
                              (p['sku'] ?? '').toString().trim().toLowerCase() == code;
                        }).toList();

                        _scannerCtrl?.dispose();
                        _scannerCtrl = null;
                        setState(() => _showCamera = false);

                        if (match.isNotEmpty) {
                          _addToCart(match.first);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('+ 1 ${match.first['name']} masuk keranjang'),
                              backgroundColor: Colors.green,
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Kode "${raw.trim()}" belum terdaftar di daftar barang.'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
                  ),
                  Center(
                    child: Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.amber, width: 2.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: Colors.black54),
                      icon: const Icon(Icons.flash_on, color: Colors.amber, size: 20),
                      onPressed: () => _scannerCtrl?.toggleTorch(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'retail', label: Text('Eceran')),
            ButtonSegment(value: 'contractor', label: Text('Tukang')),
            ButtonSegment(value: 'project', label: Text('Proyek')),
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
          decoration: const InputDecoration(labelText: 'Metode Pembayaran', isDense: true),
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
            decoration: const InputDecoration(labelText: 'Pilih Pelanggan Proyek', isDense: true),
            items: _customers
                .map((c) => DropdownMenuItem(
                      value: c['id'].toString(),
                      child: Text('${c['name']} - ${c['project_name'] ?? 'Umum'}'),
                    ))
                .toList(),
            onChanged: (v) {
              setState(() {
                _selectedCustomerId = v;
                final cust = _customers.firstWhere((c) => c['id'].toString() == v, orElse: () => {});
                if (cust.isNotEmpty) {
                  _walkinAddressCtrl.text = (cust['address'] ?? cust['project_name'] ?? '').toString();
                }
              });
            },
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _paidCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'DP / Dibayar Awal (Rp)', isDense: true),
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
                flex: 5,
                child: TextField(
                  controller: _walkinNameCtrl,
                  onChanged: _onWalkinNameChanged,
                  decoration: InputDecoration(
                    labelText: 'Nama Pembeli',
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: 'Pilih Pembeli Lama',
                      icon: const Icon(Icons.contacts, size: 18),
                      onPressed: _showSavedBuyersPicker,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: TextField(
                  controller: _walkinPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  onChanged: _onWalkinPhoneChanged,
                  decoration: const InputDecoration(
                    labelText: 'No. WA Pembeli',
                    hintText: '0812xxxx',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          if (_matchedBuyerHint != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  const Icon(Icons.verified, size: 14, color: Colors.green),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _matchedBuyerHint!,
                      style: TextStyle(fontSize: 11.5, color: Colors.green.shade800, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
        ],
        const Divider(height: 14),
        Expanded(
          child: _cart.isEmpty
              ? const Center(child: Text('Keranjang belanja kosong'))
              : ListView.builder(
                  itemCount: _cart.length,
                  itemBuilder: (ctx, idx) {
                    final item = _cart[idx];
                    final qtyCtrl = _getQtyController(item);
                    final currentQty = (item['qty'] as num).toDouble();

                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item['product_name'],
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                  onPressed: () => _removeCartItem(idx),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                DropdownButton<String>(
                                  value: item['source_location'],
                                  isDense: true,
                                  items: const [
                                    DropdownMenuItem(value: 'display', child: Text('Dari Display')),
                                    DropdownMenuItem(value: 'gudang', child: Text('Dari Gudang')),
                                  ],
                                  onChanged: (loc) => setState(() => item['source_location'] = loc),
                                ),
                                Text(
                                  _rp.format(item['subtotal']),
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E3A8A)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton.outlined(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.remove, size: 18),
                                  onPressed: () {
                                    if (currentQty > 1) {
                                      _updateItemQty(idx, currentQty - 1);
                                    } else {
                                      _removeCartItem(idx);
                                    }
                                  },
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 74,
                                  height: 36,
                                  child: TextField(
                                    controller: qtyCtrl,
                                    textAlign: TextAlign.center,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                    ),
                                    onTap: () {
                                      qtyCtrl.selection = TextSelection(
                                        baseOffset: 0,
                                        extentOffset: qtyCtrl.text.length,
                                      );
                                    },
                                    onChanged: (val) {
                                      final parsed = double.tryParse(val.replaceAll(',', '.'));
                                      if (parsed != null && parsed > 0) {
                                        _updateItemQty(idx, parsed, updateTextField: false);
                                      }
                                    },
                                    onSubmitted: (val) {
                                      final parsed = double.tryParse(val.replaceAll(',', '.'));
                                      if (parsed == null || parsed <= 0) {
                                        _updateItemQty(idx, 1.0, updateTextField: true);
                                      } else {
                                        _updateItemQty(idx, parsed, updateTextField: true);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton.outlined(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add, size: 18),
                                  onPressed: () => _updateItemQty(idx, currentQty + 1),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: _isOwner ? () => _showEditCartItemPriceDialog(idx) : null,
                                    child: Text(
                                      '${item['unit']} (@ ${_rp.format(item['sell_price'])})${_isOwner ? ' ✎' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _isOwner ? Colors.blue.shade800 : Colors.grey,
                                      ),
                                      overflow: TextOverflow.ellipsis,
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
        if (_isOwner)
          TextField(
            controller: _discountCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Diskon Khusus Owner (Rp)', isDense: true),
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
