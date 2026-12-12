import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/timers/background_scheduler.dart';
import 'package:cookbox_api/utils/notifications.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:cookbox_api/utils/push_notifications.dart';

/// Fungsi pengirim push notification untuk satu notifikasi
/// (dapat di-mock di unit test).
typedef PushNotificationSender = Future<void> Function(
  Database db,
  FcmService fcm, {
  required int notificationId,
});

/// Kandidat pesanan yang siap dinaikkan statusnya oleh job timer M3-02.
class OrderTransitionCandidate {
  /// Membuat [OrderTransitionCandidate].
  const OrderTransitionCandidate({
    required this.id,
    required this.orderCode,
    required this.userId,
    required this.status,
    required this.deliveryMethod,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.total,
  });

  /// ID numerik baris `cookbox_app.orders.id`.
  final int id;

  /// Kode pesanan (`order_code`), contoh `CKB-90214`.
  final String orderCode;

  /// ID pemilik pesanan (`user_id`).
  final int userId;

  /// Status saat ini (`dikemas` atau `dikirim`).
  final String status;

  /// Metode pengiriman (`diantar` atau `ambil_sendiri`).
  final String deliveryMethod;

  /// Metode pembayaran (`qris`, `transfer_va`, atau `cod`).
  final String paymentMethod;

  /// Status pembayaran (`unpaid` atau `paid`).
  final String paymentStatus;

  /// Total tagihan pesanan dalam Rupiah.
  final int total;
}

/// Mengurai baris SQL `orders` (`row.assoc()`) menjadi
/// [OrderTransitionCandidate], atau `null` jika kolom kunci tidak valid.
OrderTransitionCandidate? parseOrderTransitionCandidate(
  Map<String, String?> row,
) {
  final id = int.tryParse(row['id'] ?? '');
  final userId = int.tryParse(row['user_id'] ?? '');
  final orderCode = (row['order_code'] ?? '').trim();
  if (id == null || userId == null || orderCode.isEmpty) {
    return null;
  }

  return OrderTransitionCandidate(
    id: id,
    orderCode: orderCode,
    userId: userId,
    status: (row['status'] ?? '').trim(),
    deliveryMethod: (row['delivery_method'] ?? '').trim(),
    paymentMethod: (row['payment_method'] ?? '').trim(),
    paymentStatus: (row['payment_status'] ?? '').trim(),
    total: int.tryParse(row['total'] ?? '') ?? 0,
  );
}

/// Menentukan apakah pesanan berstatus `dikemas` boleh naik ke `dikirim`.
///
/// Hanya pesanan yang sudah `paid` atau memakai metode `cod` yang dapat
/// diproses menjadi `dikirim`.
bool canAdvanceFromDikemas(OrderTransitionCandidate order) {
  return order.status == 'dikemas' &&
      (order.paymentStatus == 'paid' || order.paymentMethod == 'cod');
}

/// Menentukan apakah transisi `dikirim` -> `selesai` harus sekaligus menandai
/// `payment_status` menjadi `paid` dan membuat notifikasi `payment`
/// (khusus COD).
bool shouldMarkCodPaidOnComplete(OrderTransitionCandidate order) {
  return order.status == 'dikirim' &&
      order.paymentMethod == 'cod' &&
      order.paymentStatus == 'unpaid';
}

/// Membentuk judul dan isi notifikasi `order_status` sesuai status baru dan
/// metode pengiriman pesanan.
({String title, String body}) buildOrderStatusNotification({
  required String orderCode,
  required String newStatus,
  required String deliveryMethod,
}) {
  if (newStatus == 'dikirim') {
    if (deliveryMethod == 'ambil_sendiri') {
      return (
        title: 'Pesanan siap diambil',
        body: 'Pesanan $orderCode sudah siap diambil di UMKM.',
      );
    }
    return (
      title: 'Pesanan sedang dikirim',
      body: 'Pesanan $orderCode sedang dalam perjalanan ke alamatmu.',
    );
  }

  return (
    title: 'Pesanan selesai',
    body: 'Pesanan $orderCode telah selesai. Yuk beri ulasan!',
  );
}

/// Membentuk judul dan isi notifikasi `payment` saat pesanan COD diselesaikan.
({String title, String body}) buildCodPaymentNotification({
  required String orderCode,
  required int total,
}) {
  final label = paymentMethodLabel('cod');
  final formattedTotal = formatRupiah(total);
  return (
    title: 'Pembayaran berhasil',
    body: 'Pembayaran $label untuk pesanan $orderCode '
        'sebesar $formattedTotal diterima.',
  );
}

/// Job timer M3-02: menaikkan status pesanan secara otomatis dan idempoten.
///
/// Urutan eksekusi dalam satu tick:
/// 1. `dikirim` -> `selesai` (pesanan COD yang masih `unpaid` ikut diubah
///    menjadi `paid` dan mendapat notifikasi `payment` + `order_status`).
/// 2. `dikemas` -> `dikirim` (hanya jika `payment_status = 'paid'` atau
///    `payment_method = 'cod'`).
///
/// Urutan `dikirim -> selesai` dijalankan lebih dulu agar pesanan yang baru
/// naik dari `dikemas` ke `dikirim` tidak mungkin melompat langsung ke
/// `selesai` pada putaran yang sama.
Future<void> runOrderStatusJob(
  TimerJobContext context, {
  PushNotificationSender pushSender = sendPushForNotification,
}) async {
  final delaySeconds = context.config.orderStatusDelaySeconds;

  // 1. Proses `dikirim` -> `selesai` terlebih dahulu.
  final dikirimResult = await context.db.execute(
    'SELECT id, order_code, user_id, status, delivery_method, '
    'payment_method, payment_status, total '
    'FROM cookbox_app.orders '
    "WHERE status = 'dikirim' "
    'AND updated_at <= DATE_SUB(NOW(), INTERVAL :delaySeconds SECOND) '
    'ORDER BY updated_at ASC '
    'LIMIT 50',
    {'delaySeconds': delaySeconds},
  );

  for (final row in dikirimResult.rows) {
    final candidate = parseOrderTransitionCandidate(row.assoc());
    if (candidate == null) continue;
    await _advanceDikirimToSelesai(
      context,
      candidate,
      pushSender: pushSender,
    );
  }

  // 2. Proses `dikemas` -> `dikirim` (hanya pesanan paid atau COD).
  final dikemasResult = await context.db.execute(
    'SELECT id, order_code, user_id, status, delivery_method, '
    'payment_method, payment_status, total '
    'FROM cookbox_app.orders '
    "WHERE status = 'dikemas' "
    "AND (payment_status = 'paid' OR payment_method = 'cod') "
    'AND updated_at <= DATE_SUB(NOW(), INTERVAL :delaySeconds SECOND) '
    'ORDER BY updated_at ASC '
    'LIMIT 50',
    {'delaySeconds': delaySeconds},
  );

  for (final row in dikemasResult.rows) {
    final candidate = parseOrderTransitionCandidate(row.assoc());
    if (candidate == null || !canAdvanceFromDikemas(candidate)) continue;
    await _advanceDikemasToDikirim(
      context,
      candidate,
      pushSender: pushSender,
    );
  }
}

Future<void> _advanceDikemasToDikirim(
  TimerJobContext context,
  OrderTransitionCandidate order, {
  required PushNotificationSender pushSender,
}) async {
  final notificationIds = await context.db.transactional<List<int>>(
    (conn) async {
      // Update bersyarat menjaga idempotensi agar notif tidak pernah dobel.
      final updateResult = await conn.execute(
        'UPDATE cookbox_app.orders '
        "SET status = 'dikirim' "
        "WHERE id = :id AND status = 'dikemas' "
        "AND (payment_status = 'paid' OR payment_method = 'cod')",
        {'id': order.id},
      );

      if (updateResult.affectedRows.toInt() != 1) {
        return <int>[];
      }

      final message = buildOrderStatusNotification(
        orderCode: order.orderCode,
        newStatus: 'dikirim',
        deliveryMethod: order.deliveryMethod,
      );
      final notifId = await createNotification(
        conn,
        userId: order.userId,
        type: 'order_status',
        title: message.title,
        body: message.body,
        relatedId: order.id,
      );
      return <int>[notifId];
    },
  );

  for (final notifId in notificationIds) {
    await pushSender(
      context.db,
      context.fcmService,
      notificationId: notifId,
    );
  }
}

Future<void> _advanceDikirimToSelesai(
  TimerJobContext context,
  OrderTransitionCandidate order, {
  required PushNotificationSender pushSender,
}) async {
  final markCodPaid = shouldMarkCodPaidOnComplete(order);

  final notificationIds = await context.db.transactional<List<int>>(
    (conn) async {
      final updateResult = markCodPaid
          ? await conn.execute(
              'UPDATE cookbox_app.orders '
              "SET status = 'selesai', payment_status = 'paid' "
              "WHERE id = :id AND status = 'dikirim' "
              "AND payment_method = 'cod' AND payment_status = 'unpaid'",
              {'id': order.id},
            )
          : await conn.execute(
              'UPDATE cookbox_app.orders '
              "SET status = 'selesai' "
              "WHERE id = :id AND status = 'dikirim'",
              {'id': order.id},
            );

      if (updateResult.affectedRows.toInt() != 1) {
        return <int>[];
      }

      final createdIds = <int>[];

      if (markCodPaid) {
        final paymentMessage = buildCodPaymentNotification(
          orderCode: order.orderCode,
          total: order.total,
        );
        final paymentNotifId = await createNotification(
          conn,
          userId: order.userId,
          type: 'payment',
          title: paymentMessage.title,
          body: paymentMessage.body,
          relatedId: order.id,
        );
        createdIds.add(paymentNotifId);
      }

      final statusMessage = buildOrderStatusNotification(
        orderCode: order.orderCode,
        newStatus: 'selesai',
        deliveryMethod: order.deliveryMethod,
      );
      final statusNotifId = await createNotification(
        conn,
        userId: order.userId,
        type: 'order_status',
        title: statusMessage.title,
        body: statusMessage.body,
        relatedId: order.id,
      );
      createdIds.add(statusNotifId);

      return createdIds;
    },
  );

  for (final notifId in notificationIds) {
    await pushSender(
      context.db,
      context.fcmService,
      notificationId: notifId,
    );
  }
}
