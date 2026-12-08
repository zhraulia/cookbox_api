import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/auth_helpers.dart';
import 'package:cookbox_api/utils/phone.dart';
import 'package:dart_frog/dart_frog.dart';

/// POST /auth/login — Autentikasi pengguna dengan nomor HP dan password.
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

    final rawPhone = rawBody['phoneNumber'];
    final rawPassword = rawBody['password'];

    final normalizedPhone =
        rawPhone is String ? normalizePhone(rawPhone) : null;
    final password = rawPassword is String ? rawPassword : '';

    if (normalizedPhone == null || password.isEmpty) {
      return unauthorized('Nomor HP atau password salah.');
    }

    final db = context.read<Database>();
    final result = await db.execute(
      'SELECT id, name, phone_number, password_hash '
      'FROM cookbox_app.users WHERE phone_number = :phone LIMIT 1',
      {'phone': normalizedPhone},
    );

    if (result.rows.isEmpty) {
      return unauthorized('Nomor HP atau password salah.');
    }

    final row = result.rows.first;
    final passwordHash = row.colByName('password_hash') ?? '';
    if (!verifyPassword(password, passwordHash)) {
      return unauthorized('Nomor HP atau password salah.');
    }

    final userId = row.colByName('id') ?? '';
    final name = row.colByName('name') ?? '';
    final phoneNumber = row.colByName('phone_number') ?? normalizedPhone;

    final secret = Database.readJwtSecret();
    final token = createToken(userId, secret);

    return Response.json(
      body: {
        'token': token,
        'user': {
          'id': userId,
          'name': name,
          'phoneNumber': phoneNumber,
        },
      },
    );
  } on Object catch (e, st) {
    // ignore: avoid_print
    print('[POST /auth/login] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
