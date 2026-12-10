import 'package:mysql_client/mysql_client.dart';

/// Membuat satu baris notifikasi di `cookbox_app.notifications` dan
/// mengembalikan `id` notifikasi yang baru dibuat.
///
/// Fungsi ini menerima [conn] bertipe [MySQLConnection] agar dapat dipanggil
/// DI DALAM blok `db.transactional((conn) async { ... })` yang sama dengan
/// perubahan data lain (misalnya pembuatan pesanan, pembayaran, timer status,
/// promo, atau balasan laporan).
///
/// Parameter:
/// - [userId]: ID pengguna penerima notifikasi.
/// - [type]: Salah satu ENUM `'promo'`, `'order_confirmed'`, `'payment'`,
///   `'order_status'`, `'umkm_update'`, atau `'report_reply'`.
/// - [title]: Judul notifikasi (otomatis dipotong maksimal 150 karakter).
/// - [body]: Isi pesan notifikasi (otomatis dipotong maksimal 255 karakter).
/// - [relatedId]: ID numerik entitas terkait (opsional), misalnya `orders.id`
///   (bukan `order_code`).
///
/// Contoh pemakaian di dalam transaksi:
/// ```dart
/// final notifId = await db.transactional((conn) async {
///   await conn.execute('UPDATE ...', {...});
///   return createNotification(
///     conn,
///     userId: userId,
///     type: 'payment',
///     title: 'Pembayaran berhasil',
///     body: 'Pembayaran QRIS untuk pesanan CKB-90214 sebesar Rp23.000 diterima.',
///     relatedId: orderId,
///   );
/// });
/// ```
Future<int> createNotification(
  MySQLConnection conn, {
  required int userId,
  required String type,
  required String title,
  required String body,
  int? relatedId,
}) async {
  final safeTitle = title.length > 150 ? title.substring(0, 150) : title;
  final safeBody = body.length > 255 ? body.substring(0, 255) : body;

  final result = await conn.execute(
    'INSERT INTO cookbox_app.notifications '
    '(user_id, type, title, body, related_id) '
    'VALUES (:userId, :type, :title, :body, :relatedId)',
    {
      'userId': userId,
      'type': type,
      'title': safeTitle,
      'body': safeBody,
      'relatedId': relatedId,
    },
  );

  return result.lastInsertID.toInt();
}
