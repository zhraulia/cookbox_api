import 'package:bcrypt/bcrypt.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

/// Menghasilkan hash bcrypt dari password teks biasa.
String hashPassword(String plain) {
  return BCrypt.hashpw(plain, BCrypt.gensalt());
}

/// Memverifikasi password teks biasa terhadap hash bcrypt.
///
/// Mengembalikan `false` jika hash tidak cocok atau bukan format bcrypt
/// yang valid.
bool verifyPassword(String plain, String hash) {
  try {
    return BCrypt.checkpw(plain, hash);
  } on Object catch (_) {
    return false;
  }
}

/// Membuat JWT dengan payload `sub = userId` dan masa berlaku 30 hari.
///
/// Klaim `iat` dan `exp` diisi otomatis oleh `dart_jsonwebtoken`.
String createToken(String userId, String secret) {
  final jwt = JWT({'sub': userId});
  return jwt.sign(
    SecretKey(secret),
    expiresIn: const Duration(days: 30),
  );
}

/// Memverifikasi JWT dan mengembalikan nilai `sub` jika sah.
///
/// Mengembalikan `null` jika token salah, rusak, atau kedaluwarsa.
String? verifyToken(String token, String secret) {
  try {
    final jwt = JWT.verify(token, SecretKey(secret));
    final payload = jwt.payload;
    if (payload is Map<String, dynamic>) {
      final sub = payload['sub'];
      return sub is String ? sub : null;
    }
    return null;
  } on Object catch (_) {
    return null;
  }
}
