import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/follow_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Route `/follows/{umkmId}` — menangani `PUT` (ikuti) dan `DELETE` (hapus).
Future<Response> onRequest(RequestContext context, String umkmId) async {
  final method = context.request.method;
  if (method == HttpMethod.put) {
    return _handleUpsertFollow(context, umkmId);
  }
  if (method == HttpMethod.delete) {
    return _handleDeleteFollow(context, umkmId);
  }
  return methodNotAllowedResponse();
}

/// PUT /follows/{umkmId} — Mengikuti UMKM atau mengubah promo (idempoten).
Future<Response> _handleUpsertFollow(
  RequestContext context,
  String rawUmkmId,
) async {
  final parsedUmkmId = parsePositiveIntId(rawUmkmId);
  if (parsedUmkmId == null) {
    return notFound('UMKM tidak ditemukan.');
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    // Validasi bentuk JSON dan aturan input terlebih dahulu (400 / 422).
    final dynamic decoded;
    try {
      final rawBody = await context.request.body();
      decoded = jsonDecode(rawBody);
    } on Object {
      return badRequest('Body permintaan harus berupa JSON yang valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      return badRequest('Body permintaan harus berupa objek JSON.');
    }

    final validation = validateFollowBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final input = validation.data!;

    // Pastikan UMKM ada di API Platform sebelum menyimpan ke database.
    final platformClient = PlatformClient();
    final dynamic umkmJson;
    try {
      umkmJson = await platformClient.getJson('/umkms/$parsedUmkmId');
    } on PlatformUnavailableException {
      return serviceUnavailableResponse();
    }
    if (umkmJson == null) {
      return notFound('UMKM tidak ditemukan.');
    }
    if (umkmJson is! Map<String, dynamic>) {
      return serviceUnavailableResponse();
    }

    final db = context.read<Database>();
    await db.execute(
      'INSERT INTO cookbox_app.follows '
      '(user_id, umkm_id, promo_types, min_discount) '
      'VALUES (:userId, :umkmId, :promoTypes, :minDiscount) '
      'ON DUPLICATE KEY UPDATE '
      'promo_types = VALUES(promo_types), '
      'min_discount = VALUES(min_discount)',
      {
        'userId': userId,
        'umkmId': parsedUmkmId,
        'promoTypes': jsonEncode(input.types),
        'minDiscount': input.minDiscount,
      },
    );

    return Response.json(
      body: followInputToJson(umkmId: parsedUmkmId, input: input),
    );
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[PUT /follows/$rawUmkmId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// DELETE /follows/{umkmId} — Berhenti mengikuti UMKM secara idempoten.
Future<Response> _handleDeleteFollow(
  RequestContext context,
  String rawUmkmId,
) async {
  final parsedUmkmId = parsePositiveIntId(rawUmkmId);
  if (parsedUmkmId == null) {
    return notFound('UMKM tidak ditemukan.');
  }

  try {
    final authUser = context.read<AuthUser>();
    final userId = int.tryParse(authUser.userId);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final db = context.read<Database>();
    await db.execute(
      'DELETE FROM cookbox_app.follows '
      'WHERE user_id = :userId AND umkm_id = :umkmId',
      {
        'userId': userId,
        'umkmId': parsedUmkmId,
      },
    );

    return Response(statusCode: HttpStatus.noContent);
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[DELETE /follows/$rawUmkmId] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
