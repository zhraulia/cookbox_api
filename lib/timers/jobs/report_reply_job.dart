import 'package:cookbox_api/timers/background_scheduler.dart';

/// Slot job timer untuk Modul 5 (Balasan Otomatis Laporan Pusat Bantuan).
Future<void> runReportReplyJob(TimerJobContext context) async {
  // TODO(M5): Implementasikan simulasi balasan admin untuk laporan pengguna:
  // 1. Cari laporan di `cookbox_app.reports` dengan `status = 'diproses'`
  //    yang melewati batas waktu jeda.
  // 2. Dalam transaksi `context.db.transactional(...)`, lakukan UPDATE
  //    bersyarat (`WHERE id = :id AND status = 'diproses'`) untuk mengisi
  //    `status = 'dibalas'`, `admin_reply`, dan `replied_at = NOW()`.
  // 3. Jika `affectedRows == 1`, panggil `createNotification(...)` dengan
  //    `type: 'report_reply'` dan `relatedId: reportId`.
  // 4. Setelah commit, panggil `sendPushForNotification(context.db,
  //    context.fcmService, notificationId: notifId)`.
}
