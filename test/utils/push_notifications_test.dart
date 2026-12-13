import 'package:cookbox_api/utils/push_notifications.dart';
import 'package:test/test.dart';

void main() {
  group('buildFcmDataPayload & buildFcmMessagePayload', () {
    test('semua nilai data bertipe String dan menyertakan relatedId jika ada',
        () {
      final data = buildFcmDataPayload(
        type: 'order_confirmed',
        notificationId: '15',
        relatedId: 'CKB-90214',
      );

      expect(data, {
        'type': 'order_confirmed',
        'notificationId': '15',
        'relatedId': 'CKB-90214',
      });
      for (final value in data.values) {
        expect(value, isA<String>());
      }
    });

    test('relatedId null -> key relatedId dihilangkan', () {
      final data = buildFcmDataPayload(
        type: 'promo',
        notificationId: '20',
        relatedId: null,
      );

      expect(data.containsKey('relatedId'), isFalse);
      expect(data, {
        'type': 'promo',
        'notificationId': '20',
      });
    });

    test('buildFcmMessagePayload mengambil title, body, dan data dari notifikasi',
        () {
      final payload = buildFcmMessagePayload({
        'id': '99',
        'type': 'payment',
        'title': 'Pembayaran berhasil',
        'body': 'Pembayaran QRIS untuk pesanan CKB-12345 diterima.',
        'relatedId': 'CKB-12345',
      });

      expect(payload.title, 'Pembayaran berhasil');
      expect(
        payload.body,
        'Pembayaran QRIS untuk pesanan CKB-12345 diterima.',
      );
      expect(payload.data, {
        'type': 'payment',
        'notificationId': '99',
        'relatedId': 'CKB-12345',
        'title': 'Pembayaran berhasil',
        'body': 'Pembayaran QRIS untuk pesanan CKB-12345 diterima.',
      });
    });
  });
}
