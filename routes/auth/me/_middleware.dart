import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:dart_frog/dart_frog.dart';

/// Memasang autentikasi JWT hanya untuk endpoint di bawah `/auth/me`.
Handler middleware(Handler handler) {
  return handler.use(authMiddleware);
}
