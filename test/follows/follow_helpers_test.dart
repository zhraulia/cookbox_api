import 'package:cookbox_api/utils/follow_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('validateFollowBody', () {
    test('menerima payload valid dengan Diskon dan minDiscount 15..80', () {
      for (final discount in [15, 30, 80]) {
        final result = validateFollowBody({
          'types': ['Diskon', 'Produk Baru'],
          'minDiscount': discount,
        });
        expect(result.isValid, isTrue);
        expect(result.data!.types, ['Diskon', 'Produk Baru']);
        expect(result.data!.minDiscount, discount);
      }
    });

    test(
      'menerima promo valid tanpa Diskon dan mengabaikan minDiscount',
      () {
      final withoutMinDiscount = validateFollowBody({
        'types': ['Produk Baru', 'Paket Hemat'],
      });
      expect(withoutMinDiscount.isValid, isTrue);
      expect(withoutMinDiscount.data!.types, ['Produk Baru', 'Paket Hemat']);
      expect(withoutMinDiscount.data!.minDiscount, isNull);

      // Meskipun minDiscount diisi, tetap diabaikan menjadi null.
      final ignoredMinDiscount = validateFollowBody({
        'types': ['Paket Hemat'],
        'minDiscount': 999,
      });
      expect(ignoredMinDiscount.isValid, isTrue);
      expect(ignoredMinDiscount.data!.minDiscount, isNull);

      final ignoredInvalidTypeMinDiscount = validateFollowBody({
        'types': ['Produk Baru'],
        'minDiscount': 'bukan-angka',
      });
      expect(ignoredInvalidTypeMinDiscount.isValid, isTrue);
      expect(ignoredInvalidTypeMinDiscount.data!.minDiscount, isNull);
    });

    test('menolak types kosong, tidak ada, atau bukan List', () {
      for (final badTypes in [null, <dynamic>[], 'Diskon', 123, true]) {
        final result = validateFollowBody({
          'types': badTypes,
          'minDiscount': 20,
        });
        expect(
          result.isValid,
          isFalse,
          reason: 'types $badTypes harus ditolak',
        );
      }
      expect(validateFollowBody(<String, dynamic>{}).isValid, isFalse);
    });

    test('menolak elemen types yang bukan string atau tidak dikenal', () {
      for (final badElement in [123, null, '', 'Gratis Ongkir', 'diskon']) {
        final result = validateFollowBody({
          'types': [badElement],
          'minDiscount': 20,
        });
        expect(
          result.isValid,
          isFalse,
          reason: 'elemen types $badElement harus ditolak',
        );
      }
    });

    test('menolak types duplikat', () {
      final result = validateFollowBody({
        'types': ['Diskon', 'Diskon'],
        'minDiscount': 20,
      });
      expect(result.isValid, isFalse);
    });

    test(
      'menolak minDiscount invalid atau di luar 15..80 saat Diskon dipilih',
      () {
      for (final badDiscount in [null, 14, 81, -10, 20.5, '20', true]) {
        final result = validateFollowBody({
          'types': ['Diskon'],
          'minDiscount': badDiscount,
        });
        expect(
          result.isValid,
          isFalse,
          reason: 'minDiscount $badDiscount harus ditolak saat Diskon dipilih',
        );
      }

      final missingDiscount = validateFollowBody({
        'types': ['Diskon', 'Paket Hemat'],
      });
      expect(missingDiscount.isValid, isFalse);
    });
  });

  group('followInputToJson & followMapToJson', () {
    test('followInputToJson mengembalikan JSON kontrak dengan umkmId string',
        () {
      const inputWithDiscount = ValidatedFollowInput(
        types: ['Diskon', 'Produk Baru'],
        minDiscount: 30,
      );
      expect(followInputToJson(umkmId: 1, input: inputWithDiscount), {
        'umkmId': '1',
        'types': ['Diskon', 'Produk Baru'],
        'minDiscount': 30,
      });

      const inputWithoutDiscount = ValidatedFollowInput(
        types: ['Paket Hemat'],
        minDiscount: null,
      );
      final jsonWithoutDiscount = followInputToJson(
        umkmId: 2,
        input: inputWithoutDiscount,
      );
      expect(jsonWithoutDiscount['umkmId'], '2');
      expect(jsonWithoutDiscount['types'], ['Paket Hemat']);
      expect(jsonWithoutDiscount.containsKey('minDiscount'), isTrue);
      expect(jsonWithoutDiscount['minDiscount'], isNull);
    });

    test(
      'followMapToJson mengurai baris SQL follows dan min_discount null',
      () {
      final withDiscount = followMapToJson({
        'umkm_id': '1',
        'promo_types': '["Diskon", "Produk Baru"]',
        'min_discount': '30',
      });
      expect(withDiscount, {
        'umkmId': '1',
        'types': ['Diskon', 'Produk Baru'],
        'minDiscount': 30,
      });

      final withoutDiscount = followMapToJson({
        'umkm_id': '2',
        'promo_types': '["Paket Hemat"]',
        'min_discount': null,
      });
      expect(withoutDiscount['umkmId'], '2');
      expect(withoutDiscount['types'], ['Paket Hemat']);
      expect(withoutDiscount.containsKey('minDiscount'), isTrue);
      expect(withoutDiscount['minDiscount'], isNull);
    });

    test('parsePromoTypes aman terhadap nilai null, kosong, atau JSON rusak',
        () {
      expect(parsePromoTypes(null), isEmpty);
      expect(parsePromoTypes(''), isEmpty);
      expect(parsePromoTypes('{bukan json'), isEmpty);
      expect(parsePromoTypes('{"a": 1}'), isEmpty);
    });
  });
}
