import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:dart_frog/dart_frog.dart';

/// Memasang autentikasi JWT untuk seluruh endpoint di folder `/favorites`.
Handler middleware(Handler handler) {
  return handler.use(authMiddleware);
}
