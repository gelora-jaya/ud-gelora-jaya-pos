import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

typedef JsonMap = Map<String, dynamic>;

class WhatsAppService {
  static final _rp = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  static Future<void> sendInvoice({
    required String phone,
    required String invoiceNo,
    required String customerName,
    required List<JsonMap> items,
    required double total,
    required double paid,
    required double remainingDebt,
    required String paymentMethod,
  }) async {
    String cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '62${cleanPhone.substring(1)}';
    }

    final buffer = StringBuffer();
    buffer.writeln('*UD GELORA JAYA*');
    buffer.writeln('Toko Bahan Bangunan');
    buffer.writeln('--------------------------------');
    buffer.writeln('No. Faktur : *$invoiceNo*');
    buffer.writeln('Pelanggan  : $customerName');
    buffer.writeln('Tanggal    : ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}');
    buffer.writeln('--------------------------------');

    for (var item in items) {
      buffer.writeln('${item['product_name']}');
      buffer.writeln('  ${item['qty']} ${item['unit']} x ${_rp.format(item['sell_price'])} = ${_rp.format(item['subtotal'])}');
    }

    buffer.writeln('--------------------------------');
    buffer.writeln('*TOTAL      : ${_rp.format(total)}*');
    buffer.writeln('Metode     : ${paymentMethod.toUpperCase()}');
    if (remainingDebt > 0) {
      buffer.writeln('Dibayar/DP : ${_rp.format(paid)}');
      buffer.writeln('*SISA BON   : ${_rp.format(remainingDebt)}*');
    }
    buffer.writeln('--------------------------------');
    buffer.writeln('Terima kasih atas kepercayaan Anda berbelanja di UD GELORA JAYA.');

    final url = Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(buffer.toString())}');
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}
