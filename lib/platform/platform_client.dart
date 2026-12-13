import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Exception yang dilempar saat layanan Platform UMKM tidak dapat dihubungi
/// atau mengembalikan respons yang tidak valid.
class PlatformUnavailableException implements Exception {
  /// Membuat [PlatformUnavailableException] dengan pesan yang aman untuk klien.
  const PlatformUnavailableException([
    this.message = 'Layanan katalog sedang tidak tersedia.',
  ]);

  /// Pesan kesalahan generik tanpa detail teknis.
  final String message;

  @override
  String toString() => 'PlatformUnavailableException: $message';
}

/// Exception saat menu tidak ditemukan di API Platform.
class PlatformMenuNotFoundException implements Exception {
  const PlatformMenuNotFoundException();
}

/// Exception saat stok menu tidak cukup untuk dipesan.
class PlatformStockConflictException implements Exception {
  const PlatformStockConflictException();
}

/// Client HTTP bersama untuk memanggil API Platform UMKM (`umkm_platform_api`).
class PlatformClient {
  /// Membuat [PlatformClient] dengan [baseUrl] dan [httpClient] opsional
  /// (berguna untuk pengujian menggunakan `MockClient`).
  PlatformClient({
    String? baseUrl,
    http.Client? httpClient,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl ?? _readPlatformApiUrl()),
       _client = httpClient ?? http.Client();

  static const Duration _timeout = Duration(seconds: 5);

  final String _baseUrl;
  final http.Client _client;

  /// Mengambil data JSON dari [path] pada API Platform.
  /// Mengembalikan `null` jika API Platform membalas status 404.
  /// Melempar [PlatformUnavailableException] jika koneksi gagal, timeout,
  /// status 5xx, atau JSON tidak valid.
  Future<dynamic> getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final parsedBase = Uri.parse('$_baseUrl$normalizedPath');
    final uri = (query != null && query.isNotEmpty)
        ? parsedBase.replace(queryParameters: query)
        : parsedBase;

    try {
      final response = await _client.get(uri).timeout(_timeout);

      if (response.statusCode == HttpStatus.notFound) {
        return null;
      }

      if (response.statusCode >= 500 ||
          response.statusCode < 200 ||
          response.statusCode >= 300) {
        throw const PlatformUnavailableException();
      }

      return jsonDecode(response.body);
    } on PlatformUnavailableException {
      rethrow;
    } on TimeoutException {
      throw const PlatformUnavailableException();
    } on SocketException {
      throw const PlatformUnavailableException();
    } on http.ClientException {
      throw const PlatformUnavailableException();
    } on FormatException {
      throw const PlatformUnavailableException();
    } catch (_) {
      throw const PlatformUnavailableException();
    }
  }

  /// Mengambil detail menu aktif dari `GET /menus/{id}` pada API Platform.
  /// Mengembalikan `null` jika menu tidak ditemukan atau tidak aktif (404).
  Future<Map<String, dynamic>?> getMenu(int id) async {
    final data = await getJson('/menus/$id');
    if (data == null) return null;

    if (data is! Map<String, dynamic>) {
      throw const PlatformUnavailableException();
    }
    return data;
  }

  /// Mengurangi stok menu secara atomik di API Platform.
  Future<Map<String, dynamic>> reserveMenuStock(
    int menuId,
    int quantity,
  ) async {
    return _postStock('/menus/$menuId/reserve', quantity);
  }

  /// Mengembalikan stok menu saat pembuatan pesanan gagal.
  Future<void> releaseMenuStock(int menuId, int quantity) async {
    await _postStock('/menus/$menuId/release', quantity);
  }

  Future<Map<String, dynamic>> _postStock(String path, int quantity) async {
    final uri = Uri.parse('$_baseUrl$path');
    try {
      final response = await _client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'quantity': quantity}),
          )
          .timeout(_timeout);

      if (response.statusCode == HttpStatus.notFound) {
        throw const PlatformMenuNotFoundException();
      }
      if (response.statusCode == HttpStatus.conflict) {
        throw const PlatformStockConflictException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const PlatformUnavailableException();
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const PlatformUnavailableException();
      }
      return decoded;
    } on PlatformMenuNotFoundException {
      rethrow;
    } on PlatformStockConflictException {
      rethrow;
    } on PlatformUnavailableException {
      rethrow;
    } on TimeoutException {
      throw const PlatformUnavailableException();
    } on SocketException {
      throw const PlatformUnavailableException();
    } on http.ClientException {
      throw const PlatformUnavailableException();
    } on FormatException {
      throw const PlatformUnavailableException();
    } catch (_) {
      throw const PlatformUnavailableException();
    }
  }

  static String _normalizeBaseUrl(String raw) {
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  /// Membaca `PLATFORM_API_URL` dari file `.env` di folder kerja, lalu
  /// `Platform.environment`, dengan default `http://127.0.0.1:8081`.
  static String _readPlatformApiUrl() {
    final env = _loadEnv();
    final fromEnvFile = env['PLATFORM_API_URL']?.trim();
    if (fromEnvFile != null && fromEnvFile.isNotEmpty) {
      return fromEnvFile;
    }

    final fromOsEnv = Platform.environment['PLATFORM_API_URL']?.trim();
    if (fromOsEnv != null && fromOsEnv.isNotEmpty) {
      return fromOsEnv;
    }

    return 'http://127.0.0.1:8081';
  }

  static Map<String, String> _loadEnv() {
    final file = File('.env');
    if (!file.existsSync()) return {};

    final result = <String, String>{};
    for (final rawLine in file.readAsLinesSync()) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      final eqIndex = line.indexOf('=');
      if (eqIndex <= 0) continue;

      final key = line.substring(0, eqIndex).trim();
      var value = line.substring(eqIndex + 1).trim();

      // Hapus tanda kutip pembungkus jika ada.
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      result[key] = value;
    }
    return result;
  }
}
