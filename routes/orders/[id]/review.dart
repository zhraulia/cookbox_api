import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:cookbox_api/utils/review_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Route `/orders/{id}/review` — menangani `POST`, `PUT`, dan `DELETE` ulasan
/// untuk satu pesanan milik pengguna yang sedang login.
Future<Response> onRequest(RequestContext context, String id) async {
  switch (context.request.method) {
    case HttpMethod.post:
      return _handleCreateReview(context, id);
    case HttpMethod.put:
      return _handleUpdateReview(context, id);
    case HttpMethod.delete:
      return _handleDeleteReview(context, id);
    case HttpMethod.get:
    case HttpMethod.head:
    case HttpMethod.options:
    case HttpMethod.patch:
      return methodNotAllowedResponse();
  }
}

class _ParsedReviewRequest {
  const _ParsedReviewRequest({
    required this.input,
    this.photo,
  });

  final ValidatedReviewInput input;
  final ValidatedReviewPhoto? photo;
}

class _ParseReviewOutcome {
  const _ParseReviewOutcome.success(this.data) : errorResponse = null;
  const _ParseReviewOutcome.failure(this.errorResponse) : data = null;

  final _ParsedReviewRequest? data;
  final Response? errorResponse;
}

/// Membaca payload ulasan yang mendukung `application/json` (tanpa foto)
/// maupun `multipart/form-data` (dengan file `photo` opsional).
Future<_ParseReviewOutcome> _parseReviewRequest(Request request) async {
  final contentType = (request.headers['content-type'] ??
          request.headers['Content-Type'] ??
          '')
      .toLowerCase();

  if (contentType.startsWith('multipart/form-data')) {
    final FormData formData;
    try {
      formData = await request.formData();
    } on Object {
      return _ParseReviewOutcome.failure(
        badRequest('Body multipart/form-data tidak dapat dibaca.'),
      );
    }

    final validation = validateReviewFormFields(formData.fields);
    if (!validation.isValid) {
      return _ParseReviewOutcome.failure(
        validationError(validation.errorMessage!),
      );
    }

    ValidatedReviewPhoto? validatedPhoto;
    final uploadedPhoto = formData.files['photo'];
    if (uploadedPhoto != null) {
      final bytes = await readUploadedFileWithLimit(uploadedPhoto);
      if (bytes == null) {
        return _ParseReviewOutcome.failure(
          validationError('Ukuran foto ulasan maksimal 5 MB.'),
        );
      }

      // Abaikan input file kosong tanpa nama file dari form kosong.
      final hasFileName = uploadedPhoto.name.trim().isNotEmpty;
      if (bytes.isNotEmpty || hasFileName) {
        final photoValidation = validateReviewPhotoBytes(bytes);
        if (!photoValidation.isValid) {
          return _ParseReviewOutcome.failure(
            validationError(photoValidation.errorMessage!),
          );
        }
        validatedPhoto = photoValidation.data;
      }
    }

    return _ParseReviewOutcome.success(
      _ParsedReviewRequest(
        input: validation.data!,
        photo: validatedPhoto,
      ),
    );
  }

  final dynamic decoded;
  try {
    final rawBody = await request.body();
    decoded = jsonDecode(rawBody);
  } on Object {
    return _ParseReviewOutcome.failure(
      badRequest('Body permintaan harus berupa JSON yang valid.'),
    );
  }
  if (decoded is! Map<String, dynamic>) {
    return _ParseReviewOutcome.failure(
      badRequest('Body permintaan harus berupa objek JSON.'),
    );
  }

  final validation = validateReviewJsonBody(decoded);
  if (!validation.isValid) {
    return _ParseReviewOutcome.failure(
      validationError(validation.errorMessage!),
    );
  }

  return _ParseReviewOutcome.success(
    _ParsedReviewRequest(input: validation.data!),
  );
}

/// POST /orders/{id}/review — Membuat ulasan baru untuk pesanan `selesai`.
Future<Response> _handleCreateReview(
  RequestContext context,
  String orderCode,
) async {
  String? savedPhotoUrl;
  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final orderResult = await db.execute(
      'SELECT id, status '
      'FROM cookbox_app.orders '
      'WHERE order_code = :orderCode AND user_id = :userId '
      'LIMIT 1',
      {
        'orderCode': orderCode,
        'userId': userId,
      },
    );
    if (orderResult.rows.isEmpty) {
      return notFound('Pesanan tidak ditemukan.');
    }

    final orderRow = orderResult.rows.first;
    final orderId = int.tryParse(orderRow.colByName('id') ?? '');
    final status = orderRow.colByName('status') ?? '';
    if (orderId == null) {
      return serverErrorResponse();
    }

    if (status != 'selesai') {
      return validationError(
        'Ulasan hanya bisa diberikan setelah pesanan selesai.',
      );
    }

    final existingReview = await db.execute(
      'SELECT id FROM cookbox_app.reviews WHERE order_id = :orderId LIMIT 1',
      {'orderId': orderId},
    );
    if (existingReview.rows.isNotEmpty) {
      return conflict('Pesanan ini sudah memiliki ulasan.');
    }

    final parsed = await _parseReviewRequest(context.request);
    if (parsed.errorResponse != null) {
      return parsed.errorResponse!;
    }
    final payload = parsed.data!;

    if (payload.photo != null) {
      savedPhotoUrl = await saveReviewPhoto(
        orderId: orderId,
        photo: payload.photo!,
      );
    }

    final int reviewId;
    try {
      final insertResult = await db.execute(
        'INSERT INTO cookbox_app.reviews '
        '(order_id, user_id, rating, comment, photo_url) '
        'VALUES (:orderId, :userId, :rating, :comment, :photoUrl)',
        {
          'orderId': orderId,
          'userId': userId,
          'rating': payload.input.rating,
          'comment': payload.input.comment,
          'photoUrl': savedPhotoUrl,
        },
      );
      reviewId = insertResult.lastInsertID.toInt();
    } on Object catch (e) {
      await deleteLocalReviewPhoto(savedPhotoUrl);
      savedPhotoUrl = null;

      final msg = e.toString();
      if (msg.contains('1062') || msg.contains('Duplicate entry')) {
        return conflict('Pesanan ini sudah memiliki ulasan.');
      }
      rethrow;
    }

    final created = await _fetchReviewJsonById(db, reviewId: reviewId);
    if (created == null) {
      return serverErrorResponse();
    }

    return Response.json(
      statusCode: HttpStatus.created,
      body: created,
    );
  } on Object catch (e, st) {
    await deleteLocalReviewPhoto(savedPhotoUrl);
    // ignore: avoid_print
    print('[POST /orders/$orderCode/review] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// PUT /orders/{id}/review — Mengubah ulasan yang sudah ada pada pesanan.
Future<Response> _handleUpdateReview(
  RequestContext context,
  String orderCode,
) async {
  String? newSavedPhotoUrl;
  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final orderResult = await db.execute(
      'SELECT id, status '
      'FROM cookbox_app.orders '
      'WHERE order_code = :orderCode AND user_id = :userId '
      'LIMIT 1',
      {
        'orderCode': orderCode,
        'userId': userId,
      },
    );
    if (orderResult.rows.isEmpty) {
      return notFound('Pesanan tidak ditemukan.');
    }

    final orderRow = orderResult.rows.first;
    final orderId = int.tryParse(orderRow.colByName('id') ?? '');
    final status = orderRow.colByName('status') ?? '';
    if (orderId == null) {
      return serverErrorResponse();
    }

    final existingReviewResult = await db.execute(
      'SELECT id, photo_url '
      'FROM cookbox_app.reviews '
      'WHERE order_id = :orderId AND user_id = :userId '
      'LIMIT 1',
      {
        'orderId': orderId,
        'userId': userId,
      },
    );
    if (existingReviewResult.rows.isEmpty) {
      return notFound('Ulasan tidak ditemukan.');
    }

    if (status != 'selesai') {
      return validationError(
        'Ulasan hanya bisa diberikan setelah pesanan selesai.',
      );
    }

    final existingRow = existingReviewResult.rows.first;
    final reviewId = int.tryParse(existingRow.colByName('id') ?? '');
    final oldPhotoUrl = existingRow.colByName('photo_url');
    if (reviewId == null) {
      return serverErrorResponse();
    }

    final parsed = await _parseReviewRequest(context.request);
    if (parsed.errorResponse != null) {
      return parsed.errorResponse!;
    }
    final payload = parsed.data!;

    var nextPhotoUrl = oldPhotoUrl;
    if (payload.photo != null) {
      newSavedPhotoUrl = await saveReviewPhoto(
        orderId: orderId,
        photo: payload.photo!,
      );
      nextPhotoUrl = newSavedPhotoUrl;
    } else if (payload.input.removePhoto) {
      nextPhotoUrl = null;
    }

    await db.execute(
      'UPDATE cookbox_app.reviews '
      'SET rating = :rating, comment = :comment, photo_url = :photoUrl '
      'WHERE id = :reviewId AND user_id = :userId',
      {
        'rating': payload.input.rating,
        'comment': payload.input.comment,
        'photoUrl': nextPhotoUrl,
        'reviewId': reviewId,
        'userId': userId,
      },
    );

    // Hapus file foto lama hanya setelah perubahan DB tersimpan dengan sukses.
    if (oldPhotoUrl != null && oldPhotoUrl != nextPhotoUrl) {
      await deleteLocalReviewPhoto(oldPhotoUrl);
    }

    final updated = await _fetchReviewJsonById(db, reviewId: reviewId);
    if (updated == null) {
      return serverErrorResponse();
    }

    return Response.json(body: updated);
  } on Object catch (e, st) {
    await deleteLocalReviewPhoto(newSavedPhotoUrl);
    // ignore: avoid_print
    print('[PUT /orders/$orderCode/review] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// DELETE /orders/{id}/review — Menghapus ulasan milik pengguna secara permanen.
Future<Response> _handleDeleteReview(
  RequestContext context,
  String orderCode,
) async {
  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    final orderResult = await db.execute(
      'SELECT id '
      'FROM cookbox_app.orders '
      'WHERE order_code = :orderCode AND user_id = :userId '
      'LIMIT 1',
      {
        'orderCode': orderCode,
        'userId': userId,
      },
    );
    if (orderResult.rows.isEmpty) {
      return notFound('Pesanan tidak ditemukan.');
    }

    final orderId = int.tryParse(
      orderResult.rows.first.colByName('id') ?? '',
    );
    if (orderId == null) {
      return serverErrorResponse();
    }

    final existingReviewResult = await db.execute(
      'SELECT id, photo_url '
      'FROM cookbox_app.reviews '
      'WHERE order_id = :orderId AND user_id = :userId '
      'LIMIT 1',
      {
        'orderId': orderId,
        'userId': userId,
      },
    );
    if (existingReviewResult.rows.isEmpty) {
      return notFound('Ulasan tidak ditemukan.');
    }

    final reviewRow = existingReviewResult.rows.first;
    final reviewId = int.tryParse(reviewRow.colByName('id') ?? '');
    final oldPhotoUrl = reviewRow.colByName('photo_url');
    if (reviewId == null) {
      return serverErrorResponse();
    }

    final deleteResult = await db.execute(
      'DELETE FROM cookbox_app.reviews '
      'WHERE id = :reviewId AND user_id = :userId',
      {
        'reviewId': reviewId,
        'userId': userId,
      },
    );
    if (deleteResult.affectedRows.toInt() == 0) {
      return notFound('Ulasan tidak ditemukan.');
    }

    await deleteLocalReviewPhoto(oldPhotoUrl);

    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /orders/$orderCode/review] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

Future<Map<String, dynamic>?> _fetchReviewJsonById(
  Database db, {
  required int reviewId,
}) async {
  final result = await db.execute(
    'SELECT id, rating, comment, photo_url, created_at '
    'FROM cookbox_app.reviews '
    'WHERE id = :id '
    'LIMIT 1',
    {'id': reviewId},
  );
  if (result.rows.isEmpty) return null;

  return reviewMapToJson(
    result.rows.first.assoc(),
    formatTimestamp: formatIso8601WithOffset,
  );
}
