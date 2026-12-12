import 'dart:math';

import 'package:cookbox_api/utils/order_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('validateCreateOrderBody', () {
    Map<String, dynamic> validDiantarBody() => {
          'deliveryMethod': 'diantar',
          'deliveryAddress': '  Kost Bougenville No. 12, Padang  ',
          'deliveryLatitude': -0.9471,
          'deliveryLongitude': 100.4172,
          'paymentMethod': 'qris',
          'items': [
            {'menuId': '1', 'quantity': 2},
          ],
        };

    test('menerima payload diantar yang valid dan men-trim alamat', () {
      final result = validateCreateOrderBody(validDiantarBody());
      expect(result.isValid, isTrue);
      final data = result.data!;
      expect(data.deliveryMethod, 'diantar');
      expect(data.deliveryAddress, 'Kost Bougenville No. 12, Padang');
      expect(data.deliveryLatitude, -0.9471);
      expect(data.deliveryLongitude, 100.4172);
      expect(data.paymentMethod, 'qris');
      expect(data.items.length, 1);
      expect(data.items.first.menuId, 1);
      expect(data.items.first.quantity, 2);
    });

    test('ambil_sendiri mengabaikan alamat dan koordinat menjadi null', () {
      final body = {
        'deliveryMethod': 'ambil_sendiri',
        'deliveryAddress': 'Alamat yang harus diabaikan',
        'deliveryLatitude': 999, // sengaja di luar rentang, harus diabaikan
        'deliveryLongitude': 'bukan angka',
        'paymentMethod': 'cod',
        'items': [
          {'menuId': '3', 'quantity': 1},
        ],
      };

      final result = validateCreateOrderBody(body);
      expect(result.isValid, isTrue);
      final data = result.data!;
      expect(data.deliveryMethod, 'ambil_sendiri');
      expect(data.deliveryAddress, isNull);
      expect(data.deliveryLatitude, isNull);
      expect(data.deliveryLongitude, isNull);
    });

    test('diantar menolak alamat kosong atau lebih dari 255 karakter', () {
      final emptyAddr = validDiantarBody()..['deliveryAddress'] = '   ';
      expect(validateCreateOrderBody(emptyAddr).isValid, isFalse);

      final longAddr = validDiantarBody()..['deliveryAddress'] = 'a' * 256;
      expect(validateCreateOrderBody(longAddr).isValid, isFalse);
    });

    test('diantar menolak latitude/longitude di luar rentang atau bukan angka',
        () {
      final badLat = validDiantarBody()..['deliveryLatitude'] = -91.0;
      expect(validateCreateOrderBody(badLat).isValid, isFalse);

      final badLng = validDiantarBody()..['deliveryLongitude'] = 181;
      expect(validateCreateOrderBody(badLng).isValid, isFalse);

      final strLat = validDiantarBody()..['deliveryLatitude'] = '-0.9471';
      expect(validateCreateOrderBody(strLat).isValid, isFalse);
    });

    test('menolak quantity tidak valid (0, negatif, desimal, string)', () {
      for (final badQty in [0, -1, 1.5, '2', null]) {
        final body = validDiantarBody()
          ..['items'] = [
            {'menuId': '1', 'quantity': badQty},
          ];
        expect(
          validateCreateOrderBody(body).isValid,
          isFalse,
          reason: 'quantity $badQty harus ditolak',
        );
      }
    });

    test('menolak menuId duplikat atau bukan string angka positif', () {
      final duplicate = validDiantarBody()
        ..['items'] = [
          {'menuId': '1', 'quantity': 1},
          {'menuId': '1', 'quantity': 2},
        ];
      expect(validateCreateOrderBody(duplicate).isValid, isFalse);

      for (final badId in ['0', '-1', 'abc', 1, '']) {
        final body = validDiantarBody()
          ..['items'] = [
            {'menuId': badId, 'quantity': 1},
          ];
        expect(
          validateCreateOrderBody(body).isValid,
          isFalse,
          reason: 'menuId $badId harus ditolak',
        );
      }
    });

    test('menolak items kosong', () {
      final body = validDiantarBody()..['items'] = <dynamic>[];
      expect(validateCreateOrderBody(body).isValid, isFalse);
    });

    test('menolak metode pengiriman dan pembayaran yang tidak dikenal', () {
      final badDelivery = validDiantarBody()..['deliveryMethod'] = 'ojek';
      expect(validateCreateOrderBody(badDelivery).isValid, isFalse);

      final badPayment = validDiantarBody()..['paymentMethod'] = 'gopay';
      expect(validateCreateOrderBody(badPayment).isValid, isFalse);
    });
  });

  group('Perhitungan ongkir, total, format Rupiah, dan kode pesanan', () {
    test('menghitung ongkir dan total untuk diantar dan ambil_sendiri', () {
      final diantar = calculateOrderTotals(
        itemSubtotals: [18000, 12000],
        deliveryMethod: 'diantar',
      );
      expect(diantar.subtotal, 30000);
      expect(diantar.deliveryFee, 5000);
      expect(diantar.total, 35000);

      final ambil = calculateOrderTotals(
        itemSubtotals: [18000],
        deliveryMethod: 'ambil_sendiri',
      );
      expect(ambil.subtotal, 18000);
      expect(ambil.deliveryFee, 0);
      expect(ambil.total, 18000);
    });

    test('memformat nominal rupiah dengan pemisah titik ribuan', () {
      expect(formatRupiah(0), 'Rp0');
      expect(formatRupiah(500), 'Rp500');
      expect(formatRupiah(23000), 'Rp23.000');
      expect(formatRupiah(1250000), 'Rp1.250.000');
    });

    test('membuat kode pesanan sesuai format CKB-xxxxx (10000-99999)', () {
      final rng = Random(42);
      for (var i = 0; i < 20; i++) {
        final code = generateOrderCode(rng);
        expect(code, matches(RegExp(r'^CKB-[1-9]\d{4}$')));
      }
    });

    test('memetakan label metode pembayaran dengan benar', () {
      expect(paymentMethodLabel('qris'), 'QRIS');
      expect(
        paymentMethodLabel('transfer_va'),
        'Transfer Bank (Virtual Account)',
      );
    });
  });

  group('Konversi baris database menjadi JSON Order', () {
    test('orderMapToJson menghasilkan format kontrak yang persis', () {
      final itemJson = orderItemMapToJson({
        'menu_id': '1',
        'menu_title': 'Ayam Geprek Sambal Korek',
        'merchant_name': 'Dapur Bu Tini',
        'unit_price': '18000',
        'quantity': '1',
        'subtotal': '18000',
      });

      final orderJson = orderMapToJson(
        {
          'order_code': 'CKB-90214',
          'status': 'dikemas',
          'delivery_method': 'diantar',
          'delivery_address': 'Kost Bougenville No. 12, Padang',
          'delivery_latitude': '-0.9471000',
          'delivery_longitude': '100.4172000',
          'payment_method': 'qris',
          'payment_status': 'unpaid',
          'subtotal': '18000',
          'delivery_fee': '5000',
          'total': '23000',
          'created_at': '2026-11-13 10:00:00',
        },
        items: [itemJson],
        review: null,
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );

      expect(orderJson['id'], 'CKB-90214');
      expect(orderJson['status'], 'dikemas');
      expect(orderJson['deliveryMethod'], 'diantar');
      expect(orderJson['deliveryAddress'], 'Kost Bougenville No. 12, Padang');
      expect(orderJson['deliveryLatitude'], -0.9471);
      expect(orderJson['deliveryLongitude'], 100.4172);
      expect(orderJson['paymentMethod'], 'qris');
      expect(orderJson['paymentStatus'], 'unpaid');
      expect(orderJson['subtotal'], 18000);
      expect(orderJson['deliveryFee'], 5000);
      expect(orderJson['total'], 23000);
      expect(orderJson['createdAt'], '2026-11-13T10:00:00+07:00');
      expect(orderJson['items'], [
        {
          'menuId': '1',
          'title': 'Ayam Geprek Sambal Korek',
          'merchantName': 'Dapur Bu Tini',
          'price': 18000,
          'quantity': 1,
          'subtotal': 18000,
        },
      ]);
      expect(orderJson['review'], isNull);
    });

    test('orderMapToJson menjaga field nullable tetap null untuk ambil_sendiri',
        () {
      final orderJson = orderMapToJson(
        {
          'order_code': 'CKB-12345',
          'status': 'selesai',
          'delivery_method': 'ambil_sendiri',
          'delivery_address': null,
          'delivery_latitude': null,
          'delivery_longitude': null,
          'payment_method': 'cod',
          'payment_status': 'unpaid',
          'subtotal': '15000',
          'delivery_fee': '0',
          'total': '15000',
          'created_at': '2026-11-13 10:00:00',
        },
        items: const [],
        review: reviewMapToJson(
          {
            'id': '7',
            'rating': '5',
            'comment': 'Enak dan segar',
            'created_at': '2026-11-13 12:00:00',
          },
          formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
        ),
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );

      expect(orderJson.containsKey('deliveryAddress'), isTrue);
      expect(orderJson['deliveryAddress'], isNull);
      expect(orderJson.containsKey('deliveryLatitude'), isTrue);
      expect(orderJson['deliveryLatitude'], isNull);
      expect(orderJson.containsKey('deliveryLongitude'), isTrue);
      expect(orderJson['deliveryLongitude'], isNull);
      expect(orderJson['review'], {
        'id': '7',
        'rating': 5,
        'comment': 'Enak dan segar',
        'photoUrl': null,
        'createdAt': '2026-11-13T12:00:00+07:00',
      });
    });

    test('reviewMapToJson menyertakan photoUrl jika ada dan null jika kosong',
        () {
      final withPhoto = reviewMapToJson(
        {
          'id': '8',
          'rating': '4',
          'comment': 'Bumbunya pas dan cepat sampai.',
          'photo_url': '/uploads/reviews/review_8.jpg',
          'created_at': '2026-11-13 12:30:00',
        },
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );
      expect(withPhoto['photoUrl'], '/uploads/reviews/review_8.jpg');

      final withBlankPhoto = reviewMapToJson(
        {
          'id': '9',
          'rating': '5',
          'comment': 'Sangat memuaskan untuk anak kos.',
          'photo_url': '   ',
          'created_at': '2026-11-13 12:35:00',
        },
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );
      expect(withBlankPhoto.containsKey('photoUrl'), isTrue);
      expect(withBlankPhoto['photoUrl'], isNull);
    });
  });
}
