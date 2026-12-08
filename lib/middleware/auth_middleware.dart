import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/auth_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

/// Data pengguna terautentikasi yang disediakan oleh [authMiddleware].
class AuthUser {
  /// Membuat instance [AuthUser] dengan [userId] dari token JWT.
  const AuthUser(this.userId);

  /// ID pengguna (`sub` dari payload JWT).
  final String userId;
}

/// Middleware autentikasi Bearer JWT untuk route yang membutuhkan login.
Handler authMiddleware(Handler handler) {
  return (RequestContext context) async {
    final authHeader = context.request.headers['authorization'] ??
        context.request.headers['Authorization'];
    if (authHeader == null || !authHeader.startsWith('Bearer ')) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final token = authHeader.substring(7).trim();
    if (token.isEmpty) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final secret = Database.readJwtSecret();
    final userId = verifyToken(token, secret);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    return handler(context.provide<AuthUser>(() => AuthUser(userId)));
  };
}
