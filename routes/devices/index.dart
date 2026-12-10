import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/device_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /devices — Mendaftarkan atau memperbarui perangkat FCM milik user login.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
  }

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

    final validation = validateRegisterDeviceBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final input = validation.data!;

    final db = context.read<Database>();

    // Upsert: jika deviceId sudah terdaftar atas user lain, pindahkan ke user ini.
    await db.execute(
      'INSERT INTO cookbox_app.devices (user_id, device_id, platform) '
      'VALUES (:userId, :deviceId, :platform) '
      'ON DUPLICATE KEY UPDATE '
      'user_id = VALUES(user_id), platform = VALUES(platform)',
      {
        'userId': userId,
        'deviceId': input.deviceId,
        'platform': input.platform,
      },
    );

    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    // ignore: avoid_print
    print('[POST /devices] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
