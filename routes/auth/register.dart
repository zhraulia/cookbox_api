import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/auth_helpers.dart';
import 'package:cookbox_api/utils/phone.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /auth/register — Mendaftarkan pengguna baru dan mengembalikan JWT.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) {
    return methodNotAllowedResponse();
  }

  try {
    final Object? rawBody;
    try {
      rawBody = await context.request.json();
    } on Object {
      return badRequest('Body JSON tidak valid.');
    }

    if (rawBody is! Map<String, dynamic>) {
      return badRequest('Body JSON harus berupa objek.');
    }

    final rawName = rawBody['name'];
    final rawPhone = rawBody['phoneNumber'];
    final rawPassword = rawBody['password'];

    final name = rawName is String ? rawName.trim() : '';
    final password = rawPassword is String ? rawPassword : '';

    if (name.isEmpty) {
      return validationError('Nama wajib diisi.');
    }
    if (name.length > 100) {
      return validationError('Nama maksimal 100 karakter.');
    }

    final normalizedPhone =
        rawPhone is String ? normalizePhone(rawPhone) : null;
    if (normalizedPhone == null) {
      return validationError('Format nomor HP tidak valid.');
    }

    if (password.length < 8) {
      return validationError('Password minimal 8 karakter.');
    }

    final db = context.read<Database>();

    final existing = await db.execute(
      'SELECT id FROM cookbox_app.users WHERE phone_number = :phone LIMIT 1',
      {'phone': normalizedPhone},
    );
    if (existing.rows.isNotEmpty) {
      return conflict('Nomor HP sudah terdaftar.');
    }

    final passwordHash = hashPassword(password);
    late final String userId;

    try {
      final insertResult = await db.execute(
        'INSERT INTO cookbox_app.users (name, phone_number, password_hash) '
        'VALUES (:name, :phone, :passwordHash)',
        {
          'name': name,
          'phone': normalizedPhone,
          'passwordHash': passwordHash,
        },
      );
      userId = insertResult.lastInsertID.toString();
    } on Object catch (e) {
      final message = e.toString();
      if (message.contains('Duplicate entry') || message.contains('1062')) {
        return conflict('Nomor HP sudah terdaftar.');
      }
      rethrow;
    }

    final secret = Database.readJwtSecret();
    final token = createToken(userId, secret);

    return Response.json(
      statusCode: HttpStatus.created,
      body: {
        'token': token,
        'user': {
          'id': userId,
          'name': name,
          'phoneNumber': normalizedPhone,
        },
      },
    );
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[POST /auth/register] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
