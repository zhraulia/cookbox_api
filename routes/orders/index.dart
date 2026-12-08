import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/notifications.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:cookbox_api/utils/order_queries.dart';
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

    final status =
        (context.request.uri.queryParameters['status'] ?? '').trim();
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

    // Ambil data menu + UMKM asli dari umkm_platform (tanpa percaya harga client).
    final menuParams = <String, dynamic>{};
    final placeholders = <String>[];
    for (var i = 0; i < input.items.length; i++) {
      final key = 'm$i';
      placeholders.add(':$key');
      menuParams[key] = input.items[i].menuId;
    }

    final menuResult = await db.execute(
      'SELECT m.id, m.umkm_id, m.title, m.price, m.is_active, '
      'u.name AS merchant_name '
      'FROM umkm_platform.menus m '
      'INNER JOIN umkm_platform.umkms u ON m.umkm_id = u.id '
      'WHERE m.id IN (${placeholders.join(', ')})',
      menuParams,
    );

    final menusById = <int, Map<String, String?>>{};
    for (final row in menuResult.rows) {
      final id = int.tryParse(row.colByName('id') ?? '');
      if (id != null) {
        menusById[id] = row.assoc();
      }
    }

    final umkmIds = <String>{};
    var merchantName = '';
    final preparedItems = <({
      int menuId,
      String menuTitle,
      String merchantName,
      int unitPrice,
      int quantity,
      int subtotal,
    })>[];

    for (final item in input.items) {
      final menuRow = menusById[item.menuId];
      if (menuRow == null || menuRow['is_active'] != '1') {
        return validationError('Menu tidak ditemukan atau tidak aktif.');
      }

      final priceStr = menuRow['price'];
      final unitPrice = priceStr == null ? null : int.tryParse(priceStr);
      if (unitPrice == null) {
        return validationError('Menu yang dipilih belum memiliki harga.');
      }

      final umkmId = menuRow['umkm_id'] ?? '';
      umkmIds.add(umkmId);
      if (umkmIds.length > 1) {
        return validationError(
          'Pesanan hanya boleh berisi menu dari satu UMKM.',
        );
      }

      merchantName = menuRow['merchant_name'] ?? '';
      preparedItems.add((
        menuId: item.menuId,
        menuTitle: menuRow['title'] ?? '',
        merchantName: merchantName,
        unitPrice: unitPrice,
        quantity: item.quantity,
        subtotal: unitPrice * item.quantity,
      ));
    }

    final totals = calculateOrderTotals(
      itemSubtotals: preparedItems.map((e) => e.subtotal),
      deliveryMethod: input.deliveryMethod,
    );

    // Simpan order, order_items, dan notifikasi dalam satu transaksi.
    // Jika kode pesanan CKB-xxxxx bentrok dengan UNIQUE, ulangi maksimal 5 kali.
    const maxAttempts = 5;
    int? createdOrderId;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final orderCode = generateOrderCode();
      try {
        createdOrderId = await db.transactional((conn) async {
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

          await createNotification(
            conn,
            userId: userId,
            type: 'order_confirmed',
            title: 'Pesanan dikonfirmasi',
            body: 'Pesanan $orderCode dari $merchantName berhasil dibuat.',
            relatedId: orderId,
          );

          return orderId;
        });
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

    final createdOrder = await fetchOrderById(db, orderId: createdOrderId);
    if (createdOrder == null) {
      return serverErrorResponse();
    }

    return Response.json(
      statusCode: HttpStatus.created,
      body: createdOrder,
    );
  } catch (e, st) {
    // ignore: avoid_print
    print('[POST /orders] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
