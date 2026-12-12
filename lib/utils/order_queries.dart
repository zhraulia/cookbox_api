import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:mysql_client/mysql_client.dart';

/// Query SELECT kolom-kolom utama `cookbox_app.orders`.
const String baseOrderSelectSql = '''
SELECT
  id,
  order_code,
  user_id,
  status,
  delivery_method,
  delivery_address,
  delivery_latitude,
  delivery_longitude,
  payment_method,
  payment_status,
  subtotal,
  delivery_fee,
  total,
  created_at
FROM cookbox_app.orders
''';

/// Mengisi `items` dan `review` untuk kumpulan baris pesanan dengan query `IN`
/// agar tidak terjadi N+1 query.
Future<List<Map<String, dynamic>>> hydrateOrders(
  Database db,
  Iterable<ResultSetRow> rows,
) async {
  final rowList = rows.toList();
  if (rowList.isEmpty) return [];

  final params = <String, dynamic>{};
  final placeholders = <String>[];

  for (var i = 0; i < rowList.length; i++) {
    final idStr = rowList[i].colByName('id') ?? '';
    final key = 'id$i';
    placeholders.add(':$key');
    params[key] = int.tryParse(idStr) ?? 0;
  }

  final inClause = placeholders.join(', ');

  // Ambil seluruh order_items milik pesanan-pesanan di atas dalam 1 query.
  final itemsResult = await db.execute(
    'SELECT id, order_id, menu_id, menu_title, merchant_name, '
    'unit_price, quantity, subtotal '
    'FROM cookbox_app.order_items '
    'WHERE order_id IN ($inClause) '
    'ORDER BY id ASC',
    params,
  );

  final itemsByOrderId = <String, List<Map<String, dynamic>>>{};
  for (final row in itemsResult.rows) {
    final orderId = row.colByName('order_id') ?? '';
    itemsByOrderId
        .putIfAbsent(orderId, () => [])
        .add(orderItemMapToJson(row.assoc()));
  }

  // Ambil seluruh reviews milik pesanan-pesanan di atas dalam 1 query.
  final reviewsResult = await db.execute(
    'SELECT id, order_id, rating, comment, photo_url, created_at '
    'FROM cookbox_app.reviews '
    'WHERE order_id IN ($inClause)',
    params,
  );

  final reviewByOrderId = <String, Map<String, dynamic>>{};
  for (final row in reviewsResult.rows) {
    final orderId = row.colByName('order_id') ?? '';
    reviewByOrderId[orderId] = reviewMapToJson(
      row.assoc(),
      formatTimestamp: formatIso8601WithOffset,
    );
  }

  return rowList.map((row) {
    final orderId = row.colByName('id') ?? '';
    return orderMapToJson(
      row.assoc(),
      items: itemsByOrderId[orderId] ?? <Map<String, dynamic>>[],
      review: reviewByOrderId[orderId],
      formatTimestamp: formatIso8601WithOffset,
    );
  }).toList();
}

/// Mengambil satu pesanan lengkap berdasarkan `order_code` dan `user_id`,
/// atau mengembalikan null jika tidak ditemukan / bukan milik pengguna.
Future<Map<String, dynamic>?> fetchOrderByCodeForUser(
  Database db, {
  required String orderCode,
  required int userId,
}) async {
  final result = await db.execute(
    '$baseOrderSelectSql'
    'WHERE order_code = :orderCode AND user_id = :userId '
    'LIMIT 1',
    {
      'orderCode': orderCode,
      'userId': userId,
    },
  );
  if (result.rows.isEmpty) return null;

  final orders = await hydrateOrders(db, result.rows);
  return orders.first;
}

/// Mengambil satu pesanan lengkap berdasarkan `id` numerik.
Future<Map<String, dynamic>?> fetchOrderById(
  Database db, {
  required int orderId,
}) async {
  final result = await db.execute(
    '$baseOrderSelectSql'
    'WHERE id = :id '
    'LIMIT 1',
    {'id': orderId},
  );
  if (result.rows.isEmpty) return null;

  final orders = await hydrateOrders(db, result.rows);
  return orders.first;
}
