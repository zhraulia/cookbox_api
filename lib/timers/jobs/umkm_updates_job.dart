import 'package:cookbox_api/timers/background_scheduler.dart';

/// Slot job timer gabungan untuk Modul 1 (Promo Favorit) dan Modul 4
/// (Kabar UMKM yang Diikuti).
///
/// Kedua modul digabungkan dalam satu job agar proses pembacaan
/// `GET /umkm-updates` dan penandaan `cookbox_app.processed_umkm_updates`
/// bersifat atomik dan tidak saling mendahului.
Future<void> runUmkmUpdatesJob(TimerJobContext context) async {
  // TODO(M1-M4): Implementasikan pencocokan kabar promo dari API Platform:
  // 1. Panggil `await context.platformClient.getJson('/umkm-updates')`.
  // 2. Lewati update yang `id`-nya sudah ada di
  //    `cookbox_app.processed_umkm_updates`.
  // 3. Cocokkan update baru dengan:
  //    - M4 (`cookbox_app.follows`): kirim notifikasi `umkm_update` sesuai
  //      `promo_types` dan `min_discount`.
  //    - M1 (`cookbox_app.favorites`): kirim notifikasi `promo` berdasarkan
  //      `category_id` menu favorit pengguna.
  // 4. Catat `update_id` ke `cookbox_app.processed_umkm_updates` dan buat
  //    notifikasi dalam satu transaksi `context.db.transactional(...)`
  //    memakai `createNotification(...)`.
  // 5. Setelah commit, panggil `sendPushForNotification(context.db,
  //    context.fcmService, notificationId: notifId)`.
}
