import 'package:cookbox_api/db/database.dart';
import 'package:dart_frog/dart_frog.dart';

/// Middleware global untuk menyediakan koneksi database ke seluruh route.
Handler middleware(Handler handler) {
  return handler.use(
    provider<Database>((_) => Database.instance),
  );
}
