import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:mysql_client/mysql_client.dart';

/// Daftar nilai ENUM `type` pada tabel `cookbox_app.notifications`.
const Set<String> kValidNotificationTypes = {
  'promo',
  'order_confirmed',
  'payment',
  'order_status',
  'umkm_update',
  'report_reply',
};

/// Tipe notifikasi yang `related_id`-nya merujuk ke `cookbox_app.orders.id`.
const Set<String> kOrderNotificationTypes = {
  'order_confirmed',
  'payment',
  'order_status',
};

/// Memeriksa apakah query parameter `type` termasuk nilai ENUM yang valid.
bool isValidNotificationType(String type) =>
    kValidNotificationTypes.contains(type);

/// Memvalidasi query parameter `after` sebagai bilangan bulat >= 0.
/// Mengembalikan null jika bukan bilangan bulat non-negatif.
int? parseNonNegativeAfter(String raw) {
  if (!RegExp(r'^\d+$').hasMatch(raw)) return null;
  return int.tryParse(raw);
}

/// Menerjemahkan `related_id` numerik menjadi kode/ID string sesuai `type`.
///
/// - `order_confirmed`, `payment`, `order_status` -> `orders.order_code`
/// - `report_reply` -> `reports.report_code`
/// - `umkm_update`, `promo` -> `related_id` apa adanya sebagai string
/// - Jika `related_id` null atau kode tidak ditemukan -> `null`
String? resolveNotificationRelatedId({
  required String type,
  required String? rawRelatedId,
  required Map<String, String> orderCodesById,
  required Map<String, String> reportCodesById,
}) {
  if (rawRelatedId == null || rawRelatedId.isEmpty) return null;

  if (kOrderNotificationTypes.contains(type)) {
    return orderCodesById[rawRelatedId];
  }
  if (type == 'report_reply') {
    return reportCodesById[rawRelatedId];
  }
  if (type == 'umkm_update' || type == 'promo') {
    return rawRelatedId;
  }
  return null;
}

/// Mengubah satu baris `cookbox_app.notifications` (dari `row.assoc()`)
/// menjadi objek JSON sesuai kontrak API.
Map<String, dynamic> notificationMapToJson(
  Map<String, String?> row, {
  required String? relatedId,
  required String Function(String? rawTimestamp) formatTimestamp,
}) {
  return {
    'id': row['id'] ?? '',
    'type': row['type'] ?? '',
    'title': row['title'] ?? '',
    'body': row['body'] ?? '',
    'relatedId': relatedId,
    'isRead': row['is_read'] == '1',
    'createdAt': formatTimestamp(row['created_at']),
  };
}

/// Mengisi `relatedId` (menerjemahkan ke `order_code` atau `report_code`)
/// untuk kumpulan baris notifikasi milik [userId] memakai query `IN` (tanpa N+1).
///
/// Fungsi ini dipisah dari route agar dapat dipakai ulang untuk data push FCM.
Future<List<Map<String, dynamic>>> hydrateNotifications(
  Database db,
  Iterable<ResultSetRow> rows, {
  required int userId,
}) async {
  final rowList = rows.toList();
  if (rowList.isEmpty) return [];

  final orderIds = <int>{};
  final reportIds = <int>{};

  for (final row in rowList) {
    final type = row.colByName('type') ?? '';
    final rawRelatedId = row.colByName('related_id');
    if (rawRelatedId == null || rawRelatedId.isEmpty) continue;

    final parsedId = int.tryParse(rawRelatedId);
    if (parsedId == null) continue;

    if (kOrderNotificationTypes.contains(type)) {
      orderIds.add(parsedId);
    } else if (type == 'report_reply') {
      reportIds.add(parsedId);
    }
  }

  final orderCodesById = await _fetchOrderCodesById(
    db,
    userId: userId,
    orderIds: orderIds,
  );
  final reportCodesById = await _fetchReportCodesById(
    db,
    userId: userId,
    reportIds: reportIds,
  );

  return rowList.map((row) {
    final assoc = row.assoc();
    final type = assoc['type'] ?? '';
    final relatedId = resolveNotificationRelatedId(
      type: type,
      rawRelatedId: assoc['related_id'],
      orderCodesById: orderCodesById,
      reportCodesById: reportCodesById,
    );

    return notificationMapToJson(
      assoc,
      relatedId: relatedId,
      formatTimestamp: formatIso8601WithOffset,
    );
  }).toList();
}

/// Mengambil satu notifikasi terhidrasi berdasarkan `id` dan `userId`.
Future<Map<String, dynamic>?> fetchNotificationByIdForUser(
  Database db, {
  required int id,
  required int userId,
}) async {
  final result = await db.execute(
    'SELECT id, user_id, type, title, body, related_id, is_read, created_at '
    'FROM cookbox_app.notifications '
    'WHERE id = :id AND user_id = :userId '
    'LIMIT 1',
    {'id': id, 'userId': userId},
  );
  if (result.rows.isEmpty) return null;

  final items = await hydrateNotifications(db, result.rows, userId: userId);
  return items.first;
}

Future<Map<String, String>> _fetchOrderCodesById(
  Database db, {
  required int userId,
  required Set<int> orderIds,
}) async {
  if (orderIds.isEmpty) return {};

  final params = <String, dynamic>{'userId': userId};
  final placeholders = <String>[];
  var index = 0;
  for (final id in orderIds) {
    final key = 'o$index';
    placeholders.add(':$key');
    params[key] = id;
    index++;
  }

  final result = await db.execute(
    'SELECT id, order_code FROM cookbox_app.orders '
    'WHERE user_id = :userId AND id IN (${placeholders.join(', ')})',
    params,
  );

  final map = <String, String>{};
  for (final row in result.rows) {
    final id = row.colByName('id') ?? '';
    final code = row.colByName('order_code') ?? '';
    if (id.isNotEmpty && code.isNotEmpty) {
      map[id] = code;
    }
  }
  return map;
}

Future<Map<String, String>> _fetchReportCodesById(
  Database db, {
  required int userId,
  required Set<int> reportIds,
}) async {
  if (reportIds.isEmpty) return {};

  final params = <String, dynamic>{'userId': userId};
  final placeholders = <String>[];
  var index = 0;
  for (final id in reportIds) {
    final key = 'r$index';
    placeholders.add(':$key');
    params[key] = id;
    index++;
  }

  final result = await db.execute(
    'SELECT id, report_code FROM cookbox_app.reports '
    'WHERE user_id = :userId AND id IN (${placeholders.join(', ')})',
    params,
  );

  final map = <String, String>{};
  for (final row in result.rows) {
    final id = row.colByName('id') ?? '';
    final code = row.colByName('report_code') ?? '';
    if (id.isNotEmpty && code.isNotEmpty) {
      map[id] = code;
    }
  }
  return map;
}
