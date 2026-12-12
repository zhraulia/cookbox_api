import 'dart:async';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/timers/background_scheduler.dart';
import 'package:cookbox_api/utils/notifications.dart';
import 'package:cookbox_api/utils/push_notifications.dart';

/// Fungsi pengirim push notification untuk satu notifikasi.
typedef ReportReplyPushSender = Future<void> Function(
  Database db,
  FcmService fcm, {
  required int notificationId,
});

/// Data laporan yang menunggu balasan otomatis.
class ReportReplyCandidate {
  /// Membuat [ReportReplyCandidate].
  const ReportReplyCandidate({
    required this.id,
    required this.reportCode,
    required this.userId,
  });

  /// ID numerik baris `cookbox_app.reports.id`.
  final int id;

  /// Kode laporan yang terlihat oleh pengguna.
  final String reportCode;

  /// ID pemilik laporan.
  final int userId;
}

/// Mengurai baris laporan menjadi kandidat balasan, atau null jika tidak valid.
ReportReplyCandidate? parseReportReplyCandidate(Map<String, String?> row) {
  final id = int.tryParse(row['id'] ?? '');
  final userId = int.tryParse(row['user_id'] ?? '');
  final reportCode = (row['report_code'] ?? '').trim();
  if (id == null || userId == null || reportCode.isEmpty) return null;

  return ReportReplyCandidate(
    id: id,
    reportCode: reportCode,
    userId: userId,
  );
}

/// Job timer M5: membalas laporan `diproses` secara idempoten.
Future<void> runReportReplyJob(
  TimerJobContext context, {
  ReportReplyPushSender pushSender = sendPushForNotification,
}) async {
  final result = await context.db.execute(
    'SELECT id, report_code, user_id '
    'FROM cookbox_app.reports '
    'WHERE status = :status '
    'ORDER BY created_at ASC, id ASC '
    'LIMIT :batchSize',
    {'status': 'diproses', 'batchSize': 50},
  );

  for (final row in result.rows) {
    final candidate = parseReportReplyCandidate(row.assoc());
    if (candidate == null) continue;

    final notificationId = await context.db.transactional<int?>((conn) async {
      final updateResult = await conn.execute(
        'UPDATE cookbox_app.reports '
        'SET status = :newStatus, admin_reply = :adminReply, '
        'replied_at = NOW() '
        'WHERE id = :id AND status = :currentStatus',
        {
          'newStatus': 'dibalas',
          'adminReply':
              'Laporan Anda telah kami terima dan sedang kami tindak lanjuti.',
          'id': candidate.id,
          'currentStatus': 'diproses',
        },
      );
      if (updateResult.affectedRows.toInt() != 1) return null;

      return createNotification(
        conn,
        userId: candidate.userId,
        type: 'report_reply',
        title: 'Balasan untuk laporan Anda',
        body: 'Laporan ${candidate.reportCode} telah mendapat balasan.',
        relatedId: candidate.id,
      );
    });

    if (notificationId != null) {
      unawaited(
        pushSender(
          context.db,
          context.fcmService,
          notificationId: notificationId,
        ),
      );
    }
  }
}
