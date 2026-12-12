import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart' hide Barcode;
import '../services/print_service.dart';
import '../services/sync_offline_service.dart';

typedef JsonMap = Map<String, dynamic>;

class QuickScanScreen extends StatefulWidget {
  final bool isOwner;
  const QuickScanScreen({super.key, required this.isOwner});

  @override
  State<QuickScanScreen> createState() => _QuickScanScreenState();
}

class _QuickScanScreenState extends State<QuickScanScreen> {
  final _searchCtrl = TextEditingController();
  final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  MobileScannerController? _scannerCtrl;
  List<JsonMap> _allProducts = [];
  bool _loading = true;
  bool _cameraActive = false;

  @override
  void initState() {
    super.initState();
    _loadProducts();
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    _scannerCtrl?.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onAutoSync() {
    _loadProducts(silent: true);
  }

  void _toggleCamera() {
    if (_cameraActive) {
      _scannerCtrl?.dispose();
      _scannerCtrl = null;
      setState(() => _cameraActive = false);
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
      setState(() => _cameraActive = true);
    }
  }

  Future<void> _loadProducts({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final data = await SyncOfflineService.getProducts(limit: 300);
    if (mounted) {
      setState(() {
        _allProducts = data;
        _loading = false;
      });
    }
  }

  void _showBarcodeDialog(JsonMap item) {
    int copies = 1;
    final codeData = (item['barcode'] ?? 'GJ-000000').toString();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(item['name']),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: BarcodeWidget(
                  barcode: Barcode.qrCode(),
                  data: codeData,
                  width: 170,
                  height: 170,
                ),
              ),
              const SizedBox(height: 8),
              Text('Kode QR: $codeData', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 4),
              Text('Harga Eceran: ${_rp.format(item['price_retail'])} / ${item['unit']}'),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Jumlah Stiker: '),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: copies > 1 ? () => setDlgState(() => copies--) : null,
                  ),
                  Text('$copies', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => setDlgState(() => copies++),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
            FilledButton.icon(
              icon: const Icon(Icons.print),
              label: const Text('Cetak Stiker QR'),
              onPressed: () {
                Navigator.pop(ctx);
                PrintService.printBarcodeLabel(
                  barcodeCode: codeData,
                  productName: item['name'],
                  priceRetail: (item['price_retail'] as num).toDouble(),
                  unit: item['unit'],
                  copies: copies,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final results = q.isEmpty
        ? _allProducts
        : _allProducts.where((p) {
            return p['name'].toString().toLowerCase().contains(q) ||
                p['barcode'].toString().toLowerCase().contains(q) ||
                (p['sku'] ?? '').toString().toLowerCase().contains(q);
          }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Ketik nama / kode QR / barcode...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() => _searchCtrl.clear()),
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _cameraActive ? Colors.red : const Color(0xFFD97706),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                ),
                onPressed: _toggleCamera,
                icon: Icon(_cameraActive ? Icons.close : Icons.qr_code_scanner),
                label: Text(_cameraActive ? 'Tutup' : 'Scan QR/Barcode'),
              ),
            ],
          ),
          if (_cameraActive && _scannerCtrl != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 230,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: _scannerCtrl,
                      onDetect: (capture) {
                        final raw = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
                        if (raw != null && raw.trim().isNotEmpty) {
                          final scanned = raw.trim();
                          _scannerCtrl?.dispose();
                          _scannerCtrl = null;
                          setState(() {
                            _cameraActive = false;
                            _searchCtrl.text = scanned;
                          });
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Terbaca: $scanned'),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    Center(
                      child: Container(
                        width: 170,
                        height: 170,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.amber, width: 2.5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Row(
                        children: [
                          IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: Colors.black54),
                            tooltip: 'Lampu Senter',
                            icon: const Icon(Icons.flash_on, color: Colors.amber),
                            onPressed: () => _scannerCtrl?.toggleTorch(),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: Colors.black54),
                            tooltip: 'Ganti Kamera',
                            icon: const Icon(Icons.cameraswitch, color: Colors.white),
                            onPressed: () => _scannerCtrl?.switchCamera(),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      left: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Arahkan QR Code stiker atau Barcode pabrik dari jarak ±20 cm',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 11.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : results.isEmpty
                    ? const Center(child: Text('Barang tidak ditemukan.'))
                    : ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (context, index) {
                          final item = results[index];
                          final disp = (item['stock_display'] as num).toDouble();
                          final wh = (item['stock_warehouse'] as num).toDouble();
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item['name'],
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Lihat & Cetak Stiker QR',
                                        icon: const Icon(Icons.qr_code_2, color: Color(0xFF1E3A8A)),
                                        onPressed: () => _showBarcodeDialog(item),
                                      ),
                                    ],
                                  ),
                                  Text('Kode: ${item['barcode']} | Satuan: ${item['unit']}',
                                      style: const TextStyle(color: Colors.grey, fontSize: 12)),
                                  const Divider(),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 6,
                                    children: [
                                      Chip(
                                        backgroundColor: Colors.blue.shade50,
                                        label: Text('Eceran: ${_rp.format(item['price_retail'])}',
                                            style: const TextStyle(fontWeight: FontWeight.bold)),
                                      ),
                                      Chip(
                                        backgroundColor: Colors.amber.shade50,
                                        label: Text('Tukang: ${_rp.format(item['price_contractor'])}'),
                                      ),
                                      Chip(
                                        backgroundColor: Colors.green.shade50,
                                        label: Text('Proyek: ${_rp.format(item['price_project'])}'),
                                      ),
                                      if (widget.isOwner)
                                        Chip(
                                          backgroundColor: Colors.red.shade50,
                                          label: Text('HPP Modal: ${_rp.format(item['cost_price'])}'),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Colors.grey.shade100,
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text('Stok Display: $disp ${item['unit']}',
                                              style: const TextStyle(fontWeight: FontWeight.w600)),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Colors.indigo.shade50,
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text('Stok Gudang: $wh ${item['unit']}',
                                              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1E3A8A))),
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
        ],
      ),
    );
  }
}
