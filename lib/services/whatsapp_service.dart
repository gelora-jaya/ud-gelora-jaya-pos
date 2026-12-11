import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

typedef JsonMap = Map<String, dynamic>;

class WhatsAppService {
  static final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  static String _fmtQty(num v) {
    final d = v.toDouble();
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  static Future<void> sendInvoice({
    required String phone,
    required String invoiceNo,
    required String customerName,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    required String paymentMethod,
    String? driverOrPlate,
    String? deliveryAddress,
  }) async {
    String cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '62${cleanPhone.substring(1)}';
    }

    final nowStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final sb = StringBuffer();
    sb.writeln('*UD GELORA JAYA*');
    sb.writeln('Toko Bahan Bangunan');
    sb.writeln('--------------------------------');
    sb.writeln('No. Faktur : *$invoiceNo*');
    sb.writeln('Pelanggan  : $customerName');
    sb.writeln('Tanggal    : $nowStr');
    if (driverOrPlate != null && driverOrPlate.trim().isNotEmpty) {
      sb.writeln('Sopir      : ${driverOrPlate.trim()}');
    }
    if (deliveryAddress != null && deliveryAddress.trim().isNotEmpty) {
      sb.writeln('Alamat     : ${deliveryAddress.trim()}');
    }
    sb.writeln('--------------------------------');

    for (var it in items) {
      final qty = _fmtQty(it['qty'] as num);
      final unit = it['unit'] ?? 'Unit';
      final price = _rp.format(it['sell_price']);
      final sub = _rp.format(it['subtotal']);
      sb.writeln('*${it['product_name']}*');
      sb.writeln('  $qty $unit x $price = $sub');
    }

    sb.writeln('--------------------------------');
    sb.writeln('*TOTAL     : ${_rp.format(total)}*');
    sb.writeln('Metode     : ${paymentMethod.toUpperCase()}');
    if (remainingDebt > 0) {
      sb.writeln('Dibayar    : ${_rp.format(paid)}');
      sb.writeln('Sisa Bon   : ${_rp.format(remainingDebt)}');
    }
    sb.writeln('--------------------------------');
    sb.writeln('Terima kasih atas kepercayaan Anda berbelanja di *UD GELORA JAYA*.');

    final uri = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(sb.toString())}');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
