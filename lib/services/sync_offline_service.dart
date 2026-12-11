// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef JsonMap = Map<String, dynamic>;

class SyncOfflineService {
  static final _supabase = Supabase.instance.client;

  static final ValueNotifier<bool> isOnline = ValueNotifier<bool>(html.window.navigator.onLine ?? true);
  static final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);
  static final ValueNotifier<int> syncTick = ValueNotifier<int>(0);

  static const _kCacheProducts = 'udgj_cache_products_v1';
  static const _kCacheCustomers = 'udgj_cache_customers_v1';
  static const _kOfflineQueue = 'udgj_offline_queue_v1';

  static RealtimeChannel? _channel;
  static Timer? _timer;
  static bool _initialized = false;
  static bool _flushing = false;

  static void init() {
    if (_initialized) return;
    _initialized = true;

    _refreshPendingCount();

    html.window.onOnline.listen((_) {
      isOnline.value = true;
      flushQueue();
      syncTick.value++;
    });

    html.window.onOffline.listen((_) {
      isOnline.value = false;
    });

    _subscribeRealtime();

    _timer = Timer.periodic(const Duration(seconds: 6), (_) async {
      final onlineNow = html.window.navigator.onLine ?? true;
      if (isOnline.value != onlineNow) {
        isOnline.value = onlineNow;
      }
      if (onlineNow && pendingCount.value > 0) {
        await flushQueue();
      }
    });

    if (isOnline.value && pendingCount.value > 0) {
      flushQueue();
    }
  }

  static void _subscribeRealtime() {
    try {
      _channel = _supabase.channel('udgj-live-sync')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          callback: (_) {
            syncTick.value++;
          },
        )
        ..subscribe();
    } catch (_) {}
  }

  static List<JsonMap> _readQueue() {
    try {
      final raw = html.window.localStorage[_kOfflineQueue];
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw) as List;
      return decoded.map((e) => JsonMap.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  static void _writeQueue(List<JsonMap> queue) {
    html.window.localStorage[_kOfflineQueue] = jsonEncode(queue);
    pendingCount.value = queue.length;
  }

  static void _refreshPendingCount() {
    pendingCount.value = _readQueue().length;
  }

  static Future<List<JsonMap>> getProducts({int limit = 200}) async {
    try {
      final data = await _supabase.from('products').select().order('name').limit(limit);
      final list = List<JsonMap>.from(data);
      html.window.localStorage[_kCacheProducts] = jsonEncode(list);
      isOnline.value = true;
      return list;
    } catch (_) {
      final cached = html.window.localStorage[_kCacheProducts];
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached) as List;
        return decoded.map((e) => JsonMap.from(e as Map)).toList();
      }
      return [];
    }
  }

  static Future<List<JsonMap>> getCustomers({bool orderByDebt = false}) async {
    try {
      final query = _supabase.from('customers').select();
      final data = orderByDebt
          ? await query.order('total_debt', ascending: false)
          : await query.order('name');
      final list = List<JsonMap>.from(data);
      html.window.localStorage[_kCacheCustomers] = jsonEncode(list);
      isOnline.value = true;
      return list;
    } catch (_) {
      final cached = html.window.localStorage[_kCacheCustomers];
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached) as List;
        return decoded.map((e) => JsonMap.from(e as Map)).toList();
      }
      return [];
    }
  }

  static void _applyOptimisticCache(String action, JsonMap payload) {
    try {
      if (action == 'pos_sale') {
        final cachedProd = html.window.localStorage[_kCacheProducts];
        if (cachedProd != null) {
          final prods = (jsonDecode(cachedProd) as List).map((e) => JsonMap.from(e as Map)).toList();
          final items = (payload['items'] as List).map((e) => JsonMap.from(e as Map)).toList();
          for (var it in items) {
            final idx = prods.indexWhere((p) => p['id'] == it['product_id']);
            if (idx >= 0) {
              final qty = (it['qty'] as num).toDouble();
              if (it['source_location'] == 'gudang') {
                prods[idx]['stock_warehouse'] = ((prods[idx]['stock_warehouse'] as num).toDouble() - qty);
              } else {
                prods[idx]['stock_display'] = ((prods[idx]['stock_display'] as num).toDouble() - qty);
              }
            }
          }
          html.window.localStorage[_kCacheProducts] = jsonEncode(prods);
        }

        final remDebt = (payload['remaining_debt'] as num?)?.toDouble() ?? 0;
        final custId = payload['customer_id'];
        if (remDebt > 0 && custId != null) {
          final cachedCust = html.window.localStorage[_kCacheCustomers];
          if (cachedCust != null) {
            final custs = (jsonDecode(cachedCust) as List).map((e) => JsonMap.from(e as Map)).toList();
            final idx = custs.indexWhere((c) => c['id'] == custId);
            if (idx >= 0) {
              custs[idx]['total_debt'] = ((custs[idx]['total_debt'] as num?)?.toDouble() ?? 0) + remDebt;
              html.window.localStorage[_kCacheCustomers] = jsonEncode(custs);
            }
          }
        }
      } else if (action == 'stock_transfer') {
        final cachedProd = html.window.localStorage[_kCacheProducts];
        if (cachedProd != null) {
          final prods = (jsonDecode(cachedProd) as List).map((e) => JsonMap.from(e as Map)).toList();
          final idx = prods.indexWhere((p) => p['id'] == payload['product_id']);
          if (idx >= 0) {
            prods[idx]['stock_display'] = payload['new_display'];
            prods[idx]['stock_warehouse'] = payload['new_warehouse'];
            html.window.localStorage[_kCacheProducts] = jsonEncode(prods);
          }
        }
      } else if (action == 'supplier_purchase') {
        final cachedProd = html.window.localStorage[_kCacheProducts];
        if (cachedProd != null) {
          final prods = (jsonDecode(cachedProd) as List).map((e) => JsonMap.from(e as Map)).toList();
          final idx = prods.indexWhere((p) => p['id'] == payload['product_id']);
          if (idx >= 0) {
            prods[idx]['stock_warehouse'] =
                ((prods[idx]['stock_warehouse'] as num).toDouble() + (payload['qty'] as num).toDouble());
            html.window.localStorage[_kCacheProducts] = jsonEncode(prods);
          }
        }
      } else if (action == 'debt_payment') {
        final cachedCust = html.window.localStorage[_kCacheCustomers];
        if (cachedCust != null) {
          final custs = (jsonDecode(cachedCust) as List).map((e) => JsonMap.from(e as Map)).toList();
          final idx = custs.indexWhere((c) => c['id'] == payload['customer_id']);
          if (idx >= 0) {
            custs[idx]['total_debt'] = payload['new_debt'];
            html.window.localStorage[_kCacheCustomers] = jsonEncode(custs);
          }
        }
      }
    } catch (_) {}
  }

  static Future<bool> runOrQueue(String action, JsonMap payload) async {
    final online = html.window.navigator.onLine ?? true;
    if (online) {
      try {
        await _executeSingle(action, payload);
        isOnline.value = true;
        syncTick.value++;
        return false; // Terkirim langsung (online)
      } catch (e) {
        final err = e.toString().toLowerCase();
        final isNetworkErr = err.contains('socket') ||
            err.contains('failed to fetch') ||
            err.contains('clientexception') ||
            err.contains('network') ||
            err.contains('timeout');
        if (!isNetworkErr) rethrow;
      }
    }

    isOnline.value = false;
    final queue = _readQueue();
    queue.add({
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'action': action,
      'payload': payload,
      'queued_at': DateTime.now().toIso8601String(),
    });
    _writeQueue(queue);
    _applyOptimisticCache(action, payload);
    syncTick.value++;
    return true; // Tersimpan di antrean offline
  }

  static Future<void> _executeSingle(String action, JsonMap payload) async {
    if (action == 'pos_sale') {
      final saleInsert = JsonMap.from(payload['sale'] as Map);
      final items = (payload['items'] as List).map((e) => JsonMap.from(e as Map)).toList();
      final custId = payload['customer_id'];
      final remDebt = (payload['remaining_debt'] as num?)?.toDouble() ?? 0;

      if (custId != null && remDebt > 0) {
        final cust = await _supabase.from('customers').select('total_debt').eq('id', custId).single();
        final currentDebt = (cust['total_debt'] as num?)?.toDouble() ?? 0.0;
        await _supabase.from('customers').update({'total_debt': currentDebt + remDebt}).eq('id', custId);
      }

      final saleRes = await _supabase.from('sales').insert(saleInsert).select().single();
      final itemsPayload = items.map((item) => {
            'sale_id': saleRes['id'],
            'product_id': item['product_id'],
            'product_name': item['product_name'],
            'source_location': item['source_location'],
            'qty': item['qty'],
            'cost_price_snapshot': item['cost_price_snapshot'],
            'sell_price': item['sell_price'],
            'subtotal': item['subtotal'],
          }).toList();
      await _supabase.from('sale_items').insert(itemsPayload);
    } else if (action == 'stock_transfer') {
      await _supabase.from('products').update({
        'stock_display': payload['new_display'],
        'stock_warehouse': payload['new_warehouse'],
      }).eq('id', payload['product_id']);
      await _supabase.from('stock_movements').insert({
        'product_id': payload['product_id'],
        'movement_type': payload['direction'],
        'qty': payload['qty'],
        'performed_by': payload['performed_by'],
      });
    } else if (action == 'supplier_purchase') {
      String? suppId = payload['supplier_id'];
      final newSuppName = (payload['new_supplier_name'] ?? '').toString().trim();
      if (newSuppName.isNotEmpty) {
        final ins = await _supabase.from('suppliers').insert({'name': newSuppName}).select().single();
        suppId = ins['id'].toString();
      }
      final po = await _supabase.from('purchases').insert({
        'po_number': payload['po_number'],
        'supplier_id': suppId,
        'total_amount': payload['total_amount'],
        'created_by': payload['created_by'],
      }).select().single();

      await _supabase.from('purchase_items').insert({
        'purchase_id': po['id'],
        'product_id': payload['product_id'],
        'qty': payload['qty'],
        'buy_price': payload['buy_price'],
        'subtotal': payload['total_amount'],
      });
    } else if (action == 'debt_payment') {
      final custId = payload['customer_id'];
      final pay = (payload['amount_paid'] as num).toDouble();
      final cust = await _supabase.from('customers').select('total_debt').eq('id', custId).single();
      final currentDebt = (cust['total_debt'] as num?)?.toDouble() ?? 0.0;
      final updatedDebt = (currentDebt - pay).clamp(0.0, double.infinity);

      await _supabase.from('debt_payments').insert({
        'customer_id': custId,
        'amount_paid': pay,
        'received_by': payload['received_by'],
        'notes': payload['notes'],
      });
      await _supabase.from('customers').update({'total_debt': updatedDebt}).eq('id', custId);
    } else if (action == 'project_return') {
      await _supabase.rpc('process_project_return', params: {
        'p_customer_id': payload['p_customer_id'],
        'p_product_id': payload['p_product_id'],
        'p_qty': payload['p_qty'],
        'p_unit_refund_price': payload['p_unit_refund_price'],
        'p_notes': payload['p_notes'],
      });
    }
  }

  static Future<void> flushQueue() async {
    if (_flushing) return;
    final queue = _readQueue();
    if (queue.isEmpty) return;

    _flushing = true;
    try {
      final remaining = List<JsonMap>.from(queue);
      while (remaining.isNotEmpty) {
        final item = remaining.first;
        try {
          await _executeSingle(item['action'].toString(), JsonMap.from(item['payload'] as Map));
          remaining.removeAt(0);
          _writeQueue(remaining);
        } catch (_) {
          break;
        }
      }
      isOnline.value = true;
      syncTick.value++;
    } finally {
      _flushing = false;
    }
  }
}
