import 'dart:async' show unawaited;

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/notifications.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:cookbox_api/utils/order_queries.dart';
import 'package:cookbox_api/utils/push_notifications.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /orders/{id}/pay — Simulasi konfirmasi pembayaran pesanan.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final existingResult = await db.execute(
      '$baseOrderSelectSql'
      'WHERE order_code = :orderCode AND user_id = :userId '
      'LIMIT 1',
      {
        'orderCode': id,
        'userId': userId,
      },
    );

    if (existingResult.rows.isEmpty) {
      return notFound('Pesanan tidak ditemukan.');
    }

    final existingRow = existingResult.rows.first;
    final paymentMethod = existingRow.colByName('payment_method') ?? '';
    if (paymentMethod == 'cod') {
      return validationError('Pesanan COD dibayar saat diterima.');
    }

    final paymentStatus = existingRow.colByName('payment_status') ?? '';
    if (paymentStatus == 'paid') {
      final alreadyPaid = await hydrateOrders(db, existingResult.rows);
      return Response.json(body: alreadyPaid.first);
    }

    final orderId = int.tryParse(existingRow.colByName('id') ?? '');
    final orderCode = existingRow.colByName('order_code') ?? id;
    final total = int.tryParse(existingRow.colByName('total') ?? '') ?? 0;
    if (orderId == null) {
      return serverErrorResponse();
    }

    // Simulasi proses pembayaran selama 2 detik.
    await Future<void>.delayed(const Duration(seconds: 2));

    // Update bersyarat payment_status='unpaid' di dalam transaksi agar
    // permintaan paralel tidak menghasilkan notifikasi ganda.
    final createdNotificationId = await db.transactional<int?>((conn) async {
      final updateResult = await conn.execute(
        'UPDATE cookbox_app.orders '
        "SET payment_status = 'paid' "
        "WHERE id = :id AND payment_status = 'unpaid'",
        {'id': orderId},
      );

      if (updateResult.affectedRows.toInt() == 1) {
        final label = paymentMethodLabel(paymentMethod);
        final formattedTotal = formatRupiah(total);
        return createNotification(
          conn,
          userId: userId,
          type: 'payment',
          title: 'Pembayaran berhasil',
          body: 'Pembayaran $label untuk pesanan $orderCode '
              'sebesar $formattedTotal diterima.',
          relatedId: orderId,
        );
      }
      return null;
    });

    // Kirim push FCM di luar transaksi hanya jika notifikasi baru benar-benar dibuat.
    if (createdNotificationId != null) {
      unawaited(
        sendPushForNotification(
          db,
          FcmService.instance,
          notificationId: createdNotificationId,
        ),
      );
    }

    final updatedOrder = await fetchOrderById(db, orderId: orderId);
    if (updatedOrder == null) {
      return serverErrorResponse();
    }

    return Response.json(body: updatedOrder);
  } catch (e, st) {
    // ignore: avoid_print
    print('[POST /orders/$id/pay] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
