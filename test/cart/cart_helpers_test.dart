import 'package:cookbox_api/utils/cart_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('validateAddCartItemBody', () {
    test('menerima menuId string dan quantity valid', () {
      final result = validateAddCartItemBody({
        'menuId': '12',
        'quantity': 2,
      });

      expect(result.isValid, isTrue);
      expect(result.data!.menuId, 12);
      expect(result.data!.quantity, 2);
    });

    test('menolak menuId kosong atau bukan string angka positif', () {
      for (final menuId in ['', '0', '-1', '1.5', 12]) {
        expect(
          validateAddCartItemBody({
            'menuId': menuId,
            'quantity': 1,
          }).isValid,
          isFalse,
          reason: 'menuId $menuId harus ditolak',
        );
      }
    });

    test('menolak quantity nol, negatif, desimal, atau bukan angka', () {
      for (final quantity in [0, -1, 1.5, 'dua']) {
        expect(
          validateAddCartItemBody({
            'menuId': '12',
            'quantity': quantity,
          }).isValid,
          isFalse,
          reason: 'quantity $quantity harus ditolak',
        );
      }
    });

    test('menolak body yang bukan objek', () {
      for (final body in [null, 'teks', 1, <dynamic>[], true]) {
        expect(
          validateAddCartItemBody(body).isValid,
          isFalse,
          reason: 'body $body harus ditolak',
        );
      }
    });
  });

  group('validateUpdateCartItemBody', () {
    test('menerima quantity bilangan bulat positif', () {
      final result = validateUpdateCartItemBody({'quantity': 3});

      expect(result.isValid, isTrue);
      expect(result.data!.quantity, 3);
    });

    test('menolak quantity nol, negatif, desimal, atau bukan angka', () {
      for (final quantity in [0, -1, 2.5, 'tiga']) {
        expect(
          validateUpdateCartItemBody({'quantity': quantity}).isValid,
          isFalse,
          reason: 'quantity $quantity harus ditolak',
        );
      }
    });

    test('menolak body yang bukan objek', () {
      expect(validateUpdateCartItemBody('bukan objek').isValid, isFalse);
    });
  });
}
