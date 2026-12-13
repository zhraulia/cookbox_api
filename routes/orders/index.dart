import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/notifications.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:cookbox_api/utils/order_queries.dart';
import 'package:cookbox_api/utils/push_notifications.dart';
import 'package:dart_frog/dart_frog.dart';

/// Route `/orders` — menangani `GET /orders?status=` dan `POST /orders`.
Future<Response> onRequest(RequestContext context) async {
  switch (context.request.method) {
    case HttpMethod.get:
      return _handleGetOrders(context);
    case HttpMethod.post:
      return _handleCreateOrder(context);
    default:
      return methodNotAllowedResponse();
  }
}

/// GET /orders?status= — Daftar pesanan milik pengguna login, terbaru dulu.
Future<Response> _handleGetOrders(RequestContext context) async {
  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final status = (context.request.uri.queryParameters['status'] ?? '').trim();
    if (status.isNotEmpty && !isValidOrderStatus(status)) {
      return validationError(
        'Status pesanan harus dikemas, dikirim, atau selesai.',
      );
    }

    final db = context.read<Database>();
    final params = <String, dynamic>{'userId': userId};
    var whereClause = 'WHERE user_id = :userId ';

    if (status.isNotEmpty) {
      whereClause += 'AND status = :status ';
      params['status'] = status;
    }

    final result = await db.execute(
      '$baseOrderSelectSql'
      '$whereClause'
      'ORDER BY created_at DESC, id DESC',
      params,
    );

    if (result.rows.isEmpty) {
      return Response.json(body: <Map<String, dynamic>>[]);
    }

    final orders = await hydrateOrders(db, result.rows);
    return Response.json(body: orders);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /orders] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// POST /orders — Membuat pesanan baru beserta snapshot item dan notifikasi.
Future<Response> _handleCreateOrder(RequestContext context) async {
  final reservedItems = <({int menuId, int quantity})>[];
  var stockCommitted = false;
  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    // Pastikan body berupa objek JSON yang valid.
    dynamic decoded;
    try {
      final rawBody = await context.request.body();
      decoded = jsonDecode(rawBody);
    } catch (_) {
      return badRequest('Body permintaan harus berupa JSON yang valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      return badRequest('Body permintaan harus berupa objek JSON.');
    }

    // Validasi bentuk dan aturan input.
    final validation = validateCreateOrderBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final input = validation.data!;

    final db = context.read<Database>();

    // Ambil data menu + UMKM asli dari API Platform secara paralel
    // sebelum membuka transaksi database.
    final platformClient = PlatformClient();
    final List<Map<String, dynamic>?> fetchedMenus;
    try {
      fetchedMenus = await Future.wait(
        input.items.map((item) => platformClient.getMenu(item.menuId)),
      );
    } on PlatformUnavailableException {
      return serviceUnavailableResponse();
    }

    final umkmIds = <String>{};
    var merchantName = '';
    final preparedItems =
        <
          ({
            int menuId,
            String menuTitle,
            String merchantName,
            int unitPrice,
            int quantity,
            int subtotal,
          })
        >[];

    for (var i = 0; i < input.items.length; i++) {
      final item = input.items[i];
      final menuJson = fetchedMenus[i];
      if (menuJson == null) {
        return validationError('Menu tidak ditemukan atau tidak aktif.');
      }

      final rawPrice = menuJson['price'];
      if (rawPrice == null) {
        return validationError('Menu yang dipilih belum memiliki harga.');
      }
      if (rawPrice is! num) {
        return serverErrorResponse();
      }
      final unitPrice = rawPrice.toInt();

      final umkmId = menuJson['umkmId']?.toString() ?? '';
      umkmIds.add(umkmId);
      if (umkmIds.length > 1) {
        return validationError(
          'Pesanan hanya boleh berisi menu dari satu UMKM.',
        );
      }

      merchantName = menuJson['merchantName']?.toString() ?? '';
      preparedItems.add((
        menuId: item.menuId,
        menuTitle: menuJson['title']?.toString() ?? '',
        merchantName: merchantName,
        unitPrice: unitPrice,
        quantity: item.quantity,
        subtotal: unitPrice * item.quantity,
      ));
    }

    // Reserve stok setelah semua menu tervalidasi, sebelum membuat pesanan.
    // Jika salah satu reserve gagal, stok yang sudah terambil dikembalikan.
    for (final item in preparedItems) {
      await platformClient.reserveMenuStock(item.menuId, item.quantity);
      reservedItems.add((menuId: item.menuId, quantity: item.quantity));
    }

    final totals = calculateOrderTotals(
      itemSubtotals: preparedItems.map((e) => e.subtotal),
      deliveryMethod: input.deliveryMethod,
    );

    // Simpan order, order_items, dan notifikasi dalam satu transaksi.
    // Jika kode pesanan CKB-xxxxx bentrok dengan UNIQUE, ulangi maksimal 5 kali.
    const maxAttempts = 5;
    int? createdOrderId;
    int? createdNotificationId;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final orderCode = generateOrderCode();
      try {
        final txResult = await db.transactional((conn) async {
          final orderInsert = await conn.execute(
            'INSERT INTO cookbox_app.orders '
            '(order_code, user_id, status, delivery_method, delivery_address, '
            'delivery_latitude, delivery_longitude, payment_method, '
            'payment_status, subtotal, delivery_fee, total) '
            'VALUES '
            "(:orderCode, :userId, 'dikemas', :deliveryMethod, :deliveryAddress, "
            ':deliveryLatitude, :deliveryLongitude, :paymentMethod, '
            "'unpaid', :subtotal, :deliveryFee, :total)",
            {
              'orderCode': orderCode,
              'userId': userId,
              'deliveryMethod': input.deliveryMethod,
              'deliveryAddress': input.deliveryAddress,
              'deliveryLatitude': input.deliveryLatitude,
              'deliveryLongitude': input.deliveryLongitude,
              'paymentMethod': input.paymentMethod,
              'subtotal': totals.subtotal,
              'deliveryFee': totals.deliveryFee,
              'total': totals.total,
            },
          );

          final orderId = orderInsert.lastInsertID.toInt();

          for (final item in preparedItems) {
            await conn.execute(
              'INSERT INTO cookbox_app.order_items '
              '(order_id, menu_id, menu_title, merchant_name, '
              'unit_price, quantity, subtotal) '
              'VALUES '
              '(:orderId, :menuId, :menuTitle, :merchantName, '
              ':unitPrice, :quantity, :subtotal)',
              {
                'orderId': orderId,
                'menuId': item.menuId,
                'menuTitle': item.menuTitle,
                'merchantName': item.merchantName,
                'unitPrice': item.unitPrice,
                'quantity': item.quantity,
                'subtotal': item.subtotal,
              },
            );
          }

          final notificationId = await createNotification(
            conn,
            userId: userId,
            type: 'order_confirmed',
            title: 'Pesanan dikonfirmasi',
            body: 'Pesanan $orderCode dari $merchantName berhasil dibuat.',
            relatedId: orderId,
          );

          return (orderId: orderId, notificationId: notificationId);
        });
        createdOrderId = txResult.orderId;
        createdNotificationId = txResult.notificationId;
        stockCommitted = true;
        break;
      } catch (e) {
        final msg = e.toString();
        final isDuplicateCode =
            msg.contains('1062') || msg.contains('Duplicate entry');
        if (!isDuplicateCode || attempt == maxAttempts - 1) {
          rethrow;
        }
      }
    }

    if (createdOrderId == null) {
      return serverErrorResponse();
    }

    // Kirim push FCM di luar transaksi tanpa ditunggu agar respons tidak tertunda.
    if (createdNotificationId != null) {
      unawaited(
        sendPushForNotification(
          db,
          FcmService.instance,
          notificationId: createdNotificationId,
        ),
      );
    }

    final createdOrder = await fetchOrderById(db, orderId: createdOrderId);
    if (createdOrder == null) {
      return serverErrorResponse();
    }

    return Response.json(
      statusCode: HttpStatus.created,
      body: createdOrder,
    );
  } catch (e, st) {
    if (!stockCommitted) {
      await _releaseReservedStock(reservedItems);
    }
    if (e is PlatformStockConflictException) {
      return conflict('Stok menu tidak mencukupi.');
    }
    if (e is PlatformMenuNotFoundException) {
      return notFound('Menu tidak ditemukan.');
    }
    if (e is PlatformUnavailableException) {
      return serviceUnavailableResponse();
    }
    // ignore: avoid_print
    print('[POST /orders] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

Future<void> _releaseReservedStock(
  List<({int menuId, int quantity})> reservedItems,
) async {
  for (final item in reservedItems.reversed) {
    try {
      await PlatformClient().releaseMenuStock(item.menuId, item.quantity);
    } catch (_) {
      // Kompensasi terbaik-effort; error utama tetap dilaporkan ke klien.
    }
  }
  reservedItems.clear();
}
