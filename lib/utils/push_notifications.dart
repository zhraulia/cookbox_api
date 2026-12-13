import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/utils/notification_queries.dart';

/// Membentuk map `data` untuk payload FCM v1 (semua nilai bertipe String).
/// Jika nilai opsional null/kosong, key tersebut dihilangkan.
Map<String, String> buildFcmDataPayload({
  required String type,
  required String notificationId,
  String? relatedId,
  String? title,
  String? body,
}) {
  final data = <String, String>{
    'type': type,
    'notificationId': notificationId,
  };
  if (relatedId != null) {
    data['relatedId'] = relatedId;
  }
  if (title != null && title.isNotEmpty) {
    data['title'] = title;
  }
  if (body != null && body.isNotEmpty) {
    data['body'] = body;
  }
  return data;
}

/// Membentuk judul, isi, dan map `data` FCM dari objek notifikasi terhidrasi.
({String title, String body, Map<String, String> data}) buildFcmMessagePayload(
  Map<String, dynamic> notification,
) {
  final title = notification['title']?.toString() ?? '';
  final body = notification['body']?.toString() ?? '';
  final type = notification['type']?.toString() ?? '';
  final notificationId = notification['id']?.toString() ?? '';
  final rawRelatedId = notification['relatedId'];
  final relatedId = rawRelatedId?.toString();

  return (
    title: title,
    body: body,
    data: buildFcmDataPayload(
      type: type,
      notificationId: notificationId,
      relatedId: relatedId,
      title: title,
      body: body,
    ),
  );
}

/// Mengirim push FCM ke seluruh perangkat milik user penerima [notificationId].
///
/// Jika ada perangkat yang membalas `invalidDevice`, baris perangkat itu
/// dihapus dari `cookbox_app.devices`. Perangkat dengan hasil `failed` tetap
/// dipertahankan. Fungsi ini tidak pernah melempar exception ke pemanggil.
Future<void> sendPushForNotification(
  Database db,
  FcmService fcm, {
  required int notificationId,
}) async {
  try {
    // Ambil user_id pemilik notifikasi terlebih dahulu.
    final userResult = await db.execute(
      'SELECT user_id FROM cookbox_app.notifications WHERE id = :id LIMIT 1',
      {'id': notificationId},
    );
    if (userResult.rows.isEmpty) return;

    final userId = int.tryParse(
      userResult.rows.first.colByName('user_id') ?? '',
    );
    if (userId == null) return;

    // Gunakan helper di notification_queries.dart agar relatedId sudah berupa KODE.
    final notification = await fetchNotificationByIdForUser(
      db,
      id: notificationId,
      userId: userId,
    );
    if (notification == null) return;

    final devicesResult = await db.execute(
      'SELECT device_id FROM cookbox_app.devices WHERE user_id = :userId',
      {'userId': userId},
    );
    if (devicesResult.rows.isEmpty) return;

    final payload = buildFcmMessagePayload(notification);

    for (final row in devicesResult.rows) {
      final deviceId = row.colByName('device_id') ?? '';
      if (deviceId.isEmpty) continue;

      final sendResult = await fcm.send(
        fid: deviceId,
        title: payload.title,
        body: payload.body,
        data: payload.data,
      );

      // Hapus perangkat hanya jika token/FID sudah tidak valid (invalidDevice).
      if (sendResult == FcmSendResult.invalidDevice) {
        await db.execute(
          'DELETE FROM cookbox_app.devices '
          'WHERE device_id = :deviceId AND user_id = :userId',
          {
            'deviceId': deviceId,
            'userId': userId,
          },
        );
      }
    }
  } catch (e, st) {
    // ignore: avoid_print
    print('[sendPushForNotification] Error (notifId=$notificationId): $e');
    // ignore: avoid_print
    print(st);
  }
}
