import 'package:cookbox_api/utils/auth_helpers.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:test/test.dart';

void main() {
  const secret = 'test-jwt-secret-key';

  group('hashPassword & verifyPassword', () {
    test('verifies matching password and rejects wrong password', () {
      final hash = hashPassword('rahasia123');
      expect(verifyPassword('rahasia123', hash), isTrue);
      expect(verifyPassword('salah', hash), isFalse);
    });

    test('returns false without throwing for invalid/placeholder hash', () {
      expect(verifyPassword('rahasia123', 'placeholder_hash'), isFalse);
      expect(verifyPassword('rahasia123', ''), isFalse);
    });
  });

  group('createToken & verifyToken', () {
    test('returns userId for valid token', () {
      final token = createToken('user-42', secret);
      expect(verifyToken(token, secret), equals('user-42'));
    });

    test('returns null for malformed or garbage token', () {
      expect(verifyToken('token.ngawur.sekali', secret), isNull);
      expect(verifyToken('', secret), isNull);
    });

    test('returns null for expired token', () {
      final expiredToken = JWT({'sub': 'user-42'}).sign(
        SecretKey(secret),
        expiresIn: const Duration(seconds: -10),
      );
      expect(verifyToken(expiredToken, secret), isNull);
    });

    test('returns null when verified with a different secret', () {
      final token = createToken('user-42', secret);
      expect(verifyToken(token, 'different-secret'), isNull);
    });
  });
}
