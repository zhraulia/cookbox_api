import 'dart:async';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/timers/background_scheduler.dart';
import 'package:cookbox_api/timers/jobs/order_status_job.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mysql_client/mysql_client.dart';
import 'package:test/test.dart';

class _MockDatabase extends Mock implements Database {}

class _MockMySQLConnection extends Mock implements MySQLConnection {}

class _MockResultSet extends Mock implements IResultSet {}

class _MockResultSetRow extends Mock implements ResultSetRow {}

class _MockPlatformClient extends Mock implements PlatformClient {}

class _MockFcmService extends Mock implements FcmService {}

IResultSet _resultSetFromRows(List<Map<String, String?>> rows) {
  final mockResult = _MockResultSet();
  final mockRows = rows.map((map) {
    final row = _MockResultSetRow();
    when(row.assoc).thenReturn(map);
    when(() => row.colByName(any())).thenAnswer(
      (inv) => map[inv.positionalArguments.first as String],
    );
    return row;
  }).toList();

  when(() => mockResult.rows).thenReturn(mockRows);
  return mockResult;
}

IResultSet _mutationResult({int affectedRows = 1, int lastInsertId = 0}) {
  final mockResult = _MockResultSet();
  when(() => mockResult.affectedRows).thenReturn(BigInt.from(affectedRows));
  when(() => mockResult.lastInsertID).thenReturn(BigInt.from(lastInsertId));
  when(() => mockResult.rows).thenReturn(const []);
  return mockResult;
}

void main() {
  group('Helper transisi & teks notifikasi order_status_job', () {
    test('canAdvanceFromDikemas hanya menerima pesanan paid atau COD', () {
      const paidQris = OrderTransitionCandidate(
        id: 1,
        orderCode: 'CKB-10001',
        userId: 10,
        status: 'dikemas',
        deliveryMethod: 'diantar',
        paymentMethod: 'qris',
        paymentStatus: 'paid',
        total: 23000,
      );
      const unpaidQris = OrderTransitionCandidate(
        id: 2,
        orderCode: 'CKB-10002',
        userId: 10,
        status: 'dikemas',
        deliveryMethod: 'diantar',
        paymentMethod: 'qris',
        paymentStatus: 'unpaid',
        total: 23000,
      );
      const unpaidCod = OrderTransitionCandidate(
        id: 3,
        orderCode: 'CKB-10003',
        userId: 10,
        status: 'dikemas',
        deliveryMethod: 'ambil_sendiri',
        paymentMethod: 'cod',
        paymentStatus: 'unpaid',
        total: 18000,
      );

      expect(canAdvanceFromDikemas(paidQris), isTrue);
      expect(canAdvanceFromDikemas(unpaidQris), isFalse);
      expect(canAdvanceFromDikemas(unpaidCod), isTrue);
    });

    test('shouldMarkCodPaidOnComplete hanya true untuk dikirim + cod + unpaid',
        () {
      const codUnpaid = OrderTransitionCandidate(
        id: 1,
        orderCode: 'CKB-20001',
        userId: 10,
        status: 'dikirim',
        deliveryMethod: 'diantar',
        paymentMethod: 'cod',
        paymentStatus: 'unpaid',
        total: 23000,
      );
      const codPaid = OrderTransitionCandidate(
        id: 2,
        orderCode: 'CKB-20002',
        userId: 10,
        status: 'dikirim',
        deliveryMethod: 'diantar',
        paymentMethod: 'cod',
        paymentStatus: 'paid',
        total: 23000,
      );
      const qrisPaid = OrderTransitionCandidate(
        id: 3,
        orderCode: 'CKB-20003',
        userId: 10,
        status: 'dikirim',
        deliveryMethod: 'diantar',
        paymentMethod: 'qris',
        paymentStatus: 'paid',
        total: 23000,
      );

      expect(shouldMarkCodPaidOnComplete(codUnpaid), isTrue);
      expect(shouldMarkCodPaidOnComplete(codPaid), isFalse);
      expect(shouldMarkCodPaidOnComplete(qrisPaid), isFalse);
    });

    test('buildOrderStatusNotification menyesuaikan metode kirim & status', () {
      final diantar = buildOrderStatusNotification(
        orderCode: 'CKB-90214',
        newStatus: 'dikirim',
        deliveryMethod: 'diantar',
      );
      expect(diantar.title, 'Pesanan sedang dikirim');
      expect(diantar.body, contains('CKB-90214'));

      final ambilSendiri = buildOrderStatusNotification(
        orderCode: 'CKB-90215',
        newStatus: 'dikirim',
        deliveryMethod: 'ambil_sendiri',
      );
      expect(ambilSendiri.title, 'Pesanan siap diambil');
      expect(ambilSendiri.body, contains('CKB-90215'));

      final selesai = buildOrderStatusNotification(
        orderCode: 'CKB-90214',
        newStatus: 'selesai',
        deliveryMethod: 'diantar',
      );
      expect(selesai.title, 'Pesanan selesai');
      expect(selesai.body, contains('CKB-90214'));
    });

    test('buildCodPaymentNotification mengikuti format Kontrak API', () {
      final msg = buildCodPaymentNotification(
        orderCode: 'CKB-90214',
        total: 23000,
      );
      expect(msg.title, 'Pembayaran berhasil');
      expect(
        msg.body,
        'Pembayaran COD untuk pesanan CKB-90214 sebesar Rp23.000 diterima.',
      );
    });
  });

  group('runOrderStatusJob', () {
    late _MockDatabase db;
    late _MockMySQLConnection conn;
    late _MockFcmService fcm;
    late TimerJobContext jobContext;
    late List<String> events;
    late List<int> pushedNotifIds;

    setUp(() {
      db = _MockDatabase();
      conn = _MockMySQLConnection();
      fcm = _MockFcmService();
      events = <String>[];
      pushedNotifIds = <int>[];

      jobContext = TimerJobContext(
        db: db,
        platformClient: _MockPlatformClient(),
        fcmService: fcm,
        config: const TimerConfig(),
      );

      when(
        () => db.transactional<List<int>>(any()),
      ).thenAnswer((inv) async {
        final callback = inv.positionalArguments.first
            as FutureOr<List<int>> Function(MySQLConnection);
        events.add('tx_start');
        final result = await callback(conn);
        events.add('tx_commit');
        return result;
      });
    });

    Future<void> fakePushSender(
      Database _,
      FcmService _, {
      required int notificationId,
    }) async {
      events.add('push_$notificationId');
      pushedNotifIds.add(notificationId);
    }

    test(
        'menaikkan dikemas (paid) -> dikirim, buat notif order_status, '
        'lalu kirim FCM setelah commit', () async {
      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikirim'")),
          any(),
        ),
      ).thenAnswer((_) async => _resultSetFromRows(const []));

      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikemas'")),
          any(),
        ),
      ).thenAnswer(
        (_) async => _resultSetFromRows([
          {
            'id': '11',
            'order_code': 'CKB-11111',
            'user_id': '3',
            'status': 'dikemas',
            'delivery_method': 'diantar',
            'payment_method': 'qris',
            'payment_status': 'paid',
            'total': '23000',
          },
        ]),
      );

      when(
        () => conn.execute(
          any(that: contains("SET status = 'dikirim'")),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult());

      when(
        () => conn.execute(
          any(that: contains('INSERT INTO cookbox_app.notifications')),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult(lastInsertId: 501));

      await runOrderStatusJob(jobContext, pushSender: fakePushSender);

      expect(pushedNotifIds, [501]);
      expect(events, ['tx_start', 'tx_commit', 'push_501']);

      verify(
        () => conn.execute(
          any(that: contains('INSERT INTO cookbox_app.notifications')),
          any(
            that: predicate<Map<String, dynamic>>(
              (p) =>
                  p['userId'] == 3 &&
                  p['type'] == 'order_status' &&
                  p['relatedId'] == 11,
            ),
          ),
        ),
      ).called(1);
    });

    test(
        'menaikkan dikirim (COD unpaid) -> selesai + paid, buat 2 notif '
        '(payment & order_status) lalu kirim FCM setelah commit', () async {
      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikirim'")),
          any(),
        ),
      ).thenAnswer(
        (_) async => _resultSetFromRows([
          {
            'id': '22',
            'order_code': 'CKB-22222',
            'user_id': '5',
            'status': 'dikirim',
            'delivery_method': 'diantar',
            'payment_method': 'cod',
            'payment_status': 'unpaid',
            'total': '23000',
          },
        ]),
      );

      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikemas'")),
          any(),
        ),
      ).thenAnswer((_) async => _resultSetFromRows(const []));

      when(
        () => conn.execute(
          any(
            that: contains("SET status = 'selesai', payment_status = 'paid'"),
          ),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult());

      var nextNotifId = 600;
      final insertedTypes = <String>[];
      when(
        () => conn.execute(
          any(that: contains('INSERT INTO cookbox_app.notifications')),
          any(),
        ),
      ).thenAnswer((inv) async {
        final params = inv.positionalArguments[1] as Map<String, dynamic>;
        insertedTypes.add(params['type'] as String);
        nextNotifId++;
        return _mutationResult(lastInsertId: nextNotifId);
      });

      await runOrderStatusJob(jobContext, pushSender: fakePushSender);

      expect(insertedTypes, ['payment', 'order_status']);
      expect(pushedNotifIds, [601, 602]);
      expect(events, ['tx_start', 'tx_commit', 'push_601', 'push_602']);
    });

    test('idempoten: jika affectedRows=0 tidak membuat notif maupun FCM',
        () async {
      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikirim'")),
          any(),
        ),
      ).thenAnswer(
        (_) async => _resultSetFromRows([
          {
            'id': '33',
            'order_code': 'CKB-33333',
            'user_id': '7',
            'status': 'dikirim',
            'delivery_method': 'diantar',
            'payment_method': 'qris',
            'payment_status': 'paid',
            'total': '18000',
          },
        ]),
      );

      when(
        () => db.execute(
          any(that: contains("WHERE status = 'dikemas'")),
          any(),
        ),
      ).thenAnswer((_) async => _resultSetFromRows(const []));

      when(
        () => conn.execute(
          any(that: contains("SET status = 'selesai'")),
          any(),
        ),
      ).thenAnswer((_) async => _mutationResult(affectedRows: 0));

      await runOrderStatusJob(jobContext, pushSender: fakePushSender);

      expect(pushedNotifIds, isEmpty);
      verifyNever(
        () => conn.execute(
          any(that: contains('INSERT INTO cookbox_app.notifications')),
          any(),
        ),
      );
    });
  });
}
