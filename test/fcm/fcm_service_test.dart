import 'dart:async';
import 'dart:convert';

import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _FakeServiceAccountCredentials extends Fake
    implements ServiceAccountCredentials {}

void main() {
  group('FcmService', () {
    test('sukses 200 -> sent dan body memakai fid (bukan token)', () async {
      late Uri capturedUrl;
      late Map<String, dynamic> capturedBody;

      final mockClient = MockClient((request) async {
        capturedUrl = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"name":"projects/demo/messages/1"}', 200);
      });

      final fcm = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => mockClient,
      );

      final result = await fcm.send(
        fid: 'fid-123',
        title: 'Pesanan dikonfirmasi',
        body: 'Pesanan CKB-90214 berhasil dibuat.',
        data: const {
          'type': 'order_confirmed',
          'relatedId': 'CKB-90214',
          'notificationId': '15',
        },
      );

      expect(result, FcmSendResult.sent);
      expect(
        capturedUrl.toString(),
        'https://fcm.googleapis.com/v1/projects/demo-project/messages:send',
      );

      final message = capturedBody['message'] as Map<String, dynamic>;
      expect(message['fid'], 'fid-123');
      expect(message.containsKey('token'), isFalse);
      expect(message['notification'], {
        'title': 'Pesanan dikonfirmasi',
        'body': 'Pesanan CKB-90214 berhasil dibuat.',
      });
      expect(message['data'], {
        'type': 'order_confirmed',
        'relatedId': 'CKB-90214',
        'notificationId': '15',
      });
    });

    test('404 -> invalidDevice', () async {
      final mockClient = MockClient((request) async {
        return http.Response('{"error":{"code":404,"status":"NOT_FOUND"}}', 404);
      });

      final fcm = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => mockClient,
      );

      final result = await fcm.send(
        fid: 'fid-hilang',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '1'},
      );

      expect(result, FcmSendResult.invalidDevice);
    });

    test('error UNREGISTERED -> invalidDevice', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 400,
              'message': 'Requested entity was not found.',
              'status': 'INVALID_ARGUMENT',
              'details': [
                {
                  '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError',
                  'errorCode': 'UNREGISTERED',
                },
              ],
            },
          }),
          400,
        );
      });

      final fcm = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => mockClient,
      );

      final result = await fcm.send(
        fid: 'fid-unregistered',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '2'},
      );

      expect(result, FcmSendResult.invalidDevice);
    });

    test('400 dan 500 -> failed', () async {
      final client400 = MockClient((request) async {
        return http.Response('{"error":{"code":400,"status":"INVALID_ARGUMENT"}}', 400);
      });
      final fcm400 = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => client400,
      );
      expect(
        await fcm400.send(
          fid: 'fid-1',
          title: 'Tes',
          body: 'Tes',
          data: const {'type': 'promo', 'notificationId': '3'},
        ),
        FcmSendResult.failed,
      );

      final client500 = MockClient((request) async {
        return http.Response('Internal Server Error', 500);
      });
      final fcm500 = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => client500,
      );
      expect(
        await fcm500.send(
          fid: 'fid-1',
          title: 'Tes',
          body: 'Tes',
          data: const {'type': 'promo', 'notificationId': '4'},
        ),
        FcmSendResult.failed,
      );
    });

    test('timeout -> failed tanpa melempar exception', () async {
      final timeoutClient = MockClient((request) async {
        throw TimeoutException('Request timeout');
      });

      final fcm = FcmService(
        projectId: 'demo-project',
        authClientFactory: () async => timeoutClient,
      );

      final result = await fcm.send(
        fid: 'fid-1',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '5'},
      );

      expect(result, FcmSendResult.failed);
    });

    test('tanpa jalur kunci -> disabled', () async {
      final fcm = FcmService(serviceAccountPath: '');

      final result = await fcm.send(
        fid: 'fid-1',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '6'},
      );

      expect(result, FcmSendResult.disabled);
    });

    test('FCM_SERVICE_ACCOUNT_JSON berisi JSON langsung -> sent', () async {
      late Uri capturedUrl;
      final fakeJson = jsonEncode({
        'type': 'service_account',
        'project_id': 'demo-json-project',
        'private_key_id': 'fake-key-id',
        'private_key': 'fake-private-key',
        'client_email': 'fake@demo-json-project.iam.gserviceaccount.com',
        'client_id': '1234567890',
      });

      final mockClient = MockClient((request) async {
        capturedUrl = request.url;
        return http.Response('{"name":"projects/demo-json-project/messages/1"}', 200);
      });

      final fcm = FcmService(
        serviceAccountJson: fakeJson,
        serviceAccountPath: '',
        authClientFactory: () async => mockClient,
        credentialsParser: (_) => _FakeServiceAccountCredentials(),
      );

      final result = await fcm.send(
        fid: 'fid-json',
        title: 'Tes JSON',
        body: 'Pesan dari JSON langsung',
        data: const {'type': 'promo', 'notificationId': '7'},
      );

      expect(result, FcmSendResult.sent);
      expect(
        capturedUrl.toString(),
        'https://fcm.googleapis.com/v1/projects/demo-json-project/messages:send',
      );
    });

    test('FCM_SERVICE_ACCOUNT_JSON berisi base64 dari JSON -> sent', () async {
      late Uri capturedUrl;
      final fakeJson = jsonEncode({
        'type': 'service_account',
        'project_id': 'demo-b64-project',
        'private_key_id': 'fake-key-id',
        'private_key': 'fake-private-key',
        'client_email': 'fake@demo-b64-project.iam.gserviceaccount.com',
        'client_id': '1234567890',
      });
      final base64Json = base64Encode(utf8.encode(fakeJson));

      final mockClient = MockClient((request) async {
        capturedUrl = request.url;
        return http.Response('{"name":"projects/demo-b64-project/messages/1"}', 200);
      });

      final fcm = FcmService(
        serviceAccountJson: base64Json,
        serviceAccountPath: '',
        authClientFactory: () async => mockClient,
        credentialsParser: (_) => _FakeServiceAccountCredentials(),
      );

      final result = await fcm.send(
        fid: 'fid-b64',
        title: 'Tes Base64',
        body: 'Pesan dari base64',
        data: const {'type': 'promo', 'notificationId': '8'},
      );

      expect(result, FcmSendResult.sent);
      expect(
        capturedUrl.toString(),
        'https://fcm.googleapis.com/v1/projects/demo-b64-project/messages:send',
      );
    });

    test('JSON dan path keduanya kosong -> disabled', () async {
      final fcm = FcmService(
        serviceAccountJson: '',
        serviceAccountPath: '',
      );

      final result = await fcm.send(
        fid: 'fid-kosong',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '9'},
      );

      expect(result, FcmSendResult.disabled);
    });

    test('FCM_SERVICE_ACCOUNT_JSON rusak -> disabled tanpa melempar exception',
        () async {
      final fcmRusak = FcmService(
        serviceAccountJson: '{"project_id": "demo", "rusak": ',
        serviceAccountPath: '',
      );

      final resultRusak = await fcmRusak.send(
        fid: 'fid-rusak',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '10'},
      );

      expect(resultRusak, FcmSendResult.disabled);

      final fcmBukanBase64 = FcmService(
        serviceAccountJson: 'bukan-json-dan-bukan-base64!!!',
        serviceAccountPath: '',
      );

      final resultBukanBase64 = await fcmBukanBase64.send(
        fid: 'fid-rusak-2',
        title: 'Tes',
        body: 'Tes',
        data: const {'type': 'promo', 'notificationId': '11'},
      );

      expect(resultBukanBase64, FcmSendResult.disabled);
    });
  });
}
