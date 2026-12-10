import 'package:cookbox_api/utils/notification_queries.dart';
import 'package:test/test.dart';

void main() {
  group('notificationMapToJson', () {
    test('menghasilkan bentuk JSON sesuai kontrak (id string, isRead bool)',
        () {
      final json = notificationMapToJson(
        {
          'id': '15',
          'type': 'order_confirmed',
          'title': 'Pesanan dikonfirmasi',
          'body': 'Pesanan CKB-90214 berhasil dibuat.',
          'is_read': '0',
          'created_at': '2026-11-13 10:00:00',
        },
        relatedId: 'CKB-90214',
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );

      expect(json['id'], '15');
      expect(json['id'], isA<String>());
      expect(json['type'], 'order_confirmed');
      expect(json['title'], 'Pesanan dikonfirmasi');
      expect(json['body'], 'Pesanan CKB-90214 berhasil dibuat.');
      expect(json['relatedId'], 'CKB-90214');
      expect(json['isRead'], isFalse);
      expect(json['createdAt'], '2026-11-13T10:00:00+07:00');
    });

    test('isRead bernilai true untuk is_read=1 dan relatedId boleh null', () {
      final json = notificationMapToJson(
        {
          'id': '20',
          'type': 'promo',
          'title': 'Promo spesial',
          'body': 'Ada promo baru hari ini.',
          'is_read': '1',
          'created_at': '2026-11-13 11:00:00',
        },
        relatedId: null,
        formatTimestamp: (raw) => '${raw?.replaceFirst(' ', 'T')}+07:00',
      );

      expect(json['isRead'], isTrue);
      expect(json.containsKey('relatedId'), isTrue);
      expect(json['relatedId'], isNull);
    });
  });

  group('resolveNotificationRelatedId', () {
    const orderCodes = {'10': 'CKB-90214'};
    const reportCodes = {'5': '#LP-2041'};

    test('menerjemahkan tipe pesanan ke order_code', () {
      for (final type in ['order_confirmed', 'payment', 'order_status']) {
        expect(
          resolveNotificationRelatedId(
            type: type,
            rawRelatedId: '10',
            orderCodesById: orderCodes,
            reportCodesById: reportCodes,
          ),
          'CKB-90214',
        );
      }
    });

    test('menerjemahkan report_reply ke report_code', () {
      expect(
        resolveNotificationRelatedId(
          type: 'report_reply',
          rawRelatedId: '5',
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        '#LP-2041',
      );
    });

    test('mengembalikan related_id apa adanya sebagai string untuk umkm_update dan promo',
        () {
      expect(
        resolveNotificationRelatedId(
          type: 'umkm_update',
          rawRelatedId: '7',
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        '7',
      );
      expect(
        resolveNotificationRelatedId(
          type: 'promo',
          rawRelatedId: '12',
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        '12',
      );
    });

    test('mengembalikan null jika related_id null atau kode tidak ditemukan',
        () {
      expect(
        resolveNotificationRelatedId(
          type: 'order_confirmed',
          rawRelatedId: null,
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        isNull,
      );
      expect(
        resolveNotificationRelatedId(
          type: 'order_confirmed',
          rawRelatedId: '999',
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        isNull,
      );
      expect(
        resolveNotificationRelatedId(
          type: 'report_reply',
          rawRelatedId: '999',
          orderCodesById: orderCodes,
          reportCodesById: reportCodes,
        ),
        isNull,
      );
    });
  });

  group('Validasi parameter query GET /notifications', () {
    test('isValidNotificationType menerima 6 enum valid dan menolak lainnya',
        () {
      for (final valid in [
        'promo',
        'order_confirmed',
        'payment',
        'order_status',
        'umkm_update',
        'report_reply',
      ]) {
        expect(isValidNotificationType(valid), isTrue);
      }

      expect(isValidNotificationType('unknown'), isFalse);
      expect(isValidNotificationType('PROMO'), isFalse);
      expect(isValidNotificationType(''), isFalse);
    });

    test('parseNonNegativeAfter menerima >= 0 dan menolak negatif/bukan angka',
        () {
      expect(parseNonNegativeAfter('0'), 0);
      expect(parseNonNegativeAfter('15'), 15);

      expect(parseNonNegativeAfter('-1'), isNull);
      expect(parseNonNegativeAfter('abc'), isNull);
      expect(parseNonNegativeAfter('1.5'), isNull);
      expect(parseNonNegativeAfter(''), isNull);
    });
  });
}
