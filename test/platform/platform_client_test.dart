import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookbox_api/platform/platform_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('PlatformClient', () {
    test('getMenu mengembalikan Map JSON saat status 200', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.toString(), 'http://127.0.0.1:8081/menus/1');
        return http.Response(
          jsonEncode({
            'id': '1',
            'title': 'Ayam Geprek Sambal Korek',
            'merchantName': 'Dapur Bu Tini',
            'umkmId': '1',
            'price': 18000,
          }),
          200,
        );
      });

      final client = PlatformClient(
        baseUrl: 'http://127.0.0.1:8081',
        httpClient: mockClient,
      );

      final menu = await client.getMenu(1);
      expect(menu, isNotNull);
      expect(menu!['id'], '1');
      expect(menu['price'], 18000);
      expect(menu['umkmId'], '1');
      expect(menu['merchantName'], 'Dapur Bu Tini');
    });

    test('getMenu mengembalikan null saat status 404', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {'code': 'NOT_FOUND', 'message': 'Menu tidak ditemukan.'},
          }),
          404,
        );
      });

      final client = PlatformClient(
        baseUrl: 'http://127.0.0.1:8081',
        httpClient: mockClient,
      );

      final menu = await client.getMenu(999);
      expect(menu, isNull);
    });

    test('getJson melempar PlatformUnavailableException saat status 500',
        () async {
      final mockClient = MockClient((request) async {
        return http.Response('Internal Server Error', 500);
      });

      final client = PlatformClient(
        baseUrl: 'http://127.0.0.1:8081',
        httpClient: mockClient,
      );

      await expectLater(
        () => client.getMenu(1),
        throwsA(isA<PlatformUnavailableException>()),
      );
    });

    test(
        'getJson melempar PlatformUnavailableException saat timeout atau koneksi gagal',
        () async {
      final timeoutClient = MockClient((request) async {
        throw TimeoutException('Request timeout');
      });

      final clientWithTimeout = PlatformClient(
        baseUrl: 'http://127.0.0.1:8081',
        httpClient: timeoutClient,
      );

      await expectLater(
        () => clientWithTimeout.getMenu(1),
        throwsA(isA<PlatformUnavailableException>()),
      );

      final socketClient = MockClient((request) async {
        throw const SocketException('Connection refused');
      });

      final clientWithSocketError = PlatformClient(
        baseUrl: 'http://127.0.0.1:8081',
        httpClient: socketClient,
      );

      await expectLater(
        () => clientWithSocketError.getMenu(1),
        throwsA(isA<PlatformUnavailableException>()),
      );
    });
  });
}
