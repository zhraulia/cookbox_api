import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;

/// Hasil pengiriman satu pesan push notification melalui FCM v1.
enum FcmSendResult {
  /// Pesan berhasil diterima oleh FCM.
  sent,

  /// Token/FID perangkat sudah tidak terdaftar (404 / UNREGISTERED).
  invalidDevice,

  /// Pengiriman gagal karena error jaringan, timeout, atau error lain.
  failed,

  /// Layanan FCM dinonaktifkan karena konfigurasi kunci tidak tersedia.
  disabled,
}

/// Signature fungsi pembuat client HTTP terautentikasi (untuk injeksi di test).
typedef FcmAuthClientFactory = Future<http.Client> Function();

/// Signature fungsi parser kredensial service account (untuk injeksi di test).
typedef FcmCredentialsParser = ServiceAccountCredentials Function(
  Map<String, dynamic> json,
);

/// Layanan pengirim push notification menggunakan Firebase Cloud Messaging v1.
class FcmService {
  /// Membuat instance [FcmService].
  ///
  /// Untuk pemakaian produksi, gunakan [FcmService.instance] agar client OAuth
  /// dibuat sekali dan dipakai ulang. Parameter opsional disediakan untuk test.
  FcmService({
    String? serviceAccountJson,
    String? serviceAccountPath,
    http.Client? httpClient,
    FcmAuthClientFactory? authClientFactory,
    FcmCredentialsParser? credentialsParser,
    String? projectId,
  })  : _explicitJson = serviceAccountJson,
        _explicitPath = serviceAccountPath,
        _baseHttpClient = httpClient,
        _customAuthClientFactory = authClientFactory,
        _credentialsParser = credentialsParser,
        _customProjectId = projectId;

  static const String _fcmScope =
      'https://www.googleapis.com/auth/firebase.messaging';
  static const Duration _timeout = Duration(seconds: 10);

  static FcmService? _instance;

  /// Satu instance bersama untuk seluruh aplikasi (client OAuth dipakai ulang).
  static FcmService get instance => _instance ??= FcmService();

  final String? _explicitJson;
  final String? _explicitPath;
  final http.Client? _baseHttpClient;
  final FcmAuthClientFactory? _customAuthClientFactory;
  final FcmCredentialsParser? _credentialsParser;
  final String? _customProjectId;

  bool _initialized = false;
  bool _disabled = false;
  bool _warnedDisabled = false;
  String? _projectId;
  ServiceAccountCredentials? _credentials;
  Future<http.Client>? _authClientFuture;

  /// Mengirim satu push notification ke perangkat dengan Firebase Installation ID [fid].
  ///
  /// Method ini tidak pernah melempar exception.
  Future<FcmSendResult> send({
    required String fid,
    required String title,
    required String body,
    required Map<String, String> data,
  }) async {
    _ensureInitialized();
    if (_disabled) {
      return FcmSendResult.disabled;
    }

    try {
      final client = await _getOrCreateAuthClient();
      final projectId = _projectId!;
      final uri = Uri.parse(
        'https://fcm.googleapis.com/v1/projects/$projectId/messages:send',
      );

      final payload = jsonEncode({
        'message': {
          'fid': fid,
          'notification': {
            'title': title,
            'body': body,
          },
          'data': data,
        },
      });

      final response = await client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json; charset=UTF-8'},
            body: payload,
          )
          .timeout(_timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return FcmSendResult.sent;
      }

      // Cetak status dan body error dari FCM (bukan token/kunci) untuk diagnosis.
      // ignore: avoid_print
      print(
        '[FcmService] Gagal mengirim ke fid=$fid: '
        'HTTP ${response.statusCode} ${response.body}',
      );

      if (response.statusCode == HttpStatus.notFound ||
          _isUnregisteredResponse(response.body)) {
        return FcmSendResult.invalidDevice;
      }

      return FcmSendResult.failed;
    } catch (e) {
      // Reset future bila inisialisasi client gagal agar percobaan berikutnya bisa mencoba lagi.
      _authClientFuture = null;
      // ignore: avoid_print
      print('[FcmService] Error saat mengirim ke fid=$fid: $e');
      return FcmSendResult.failed;
    }
  }

  void _ensureInitialized() {
    if (_initialized) return;
    _initialized = true;

    // Jalur khusus test: projectId dan authClientFactory disuntik langsung.
    if (_customAuthClientFactory != null &&
        _customProjectId != null &&
        _customProjectId.isNotEmpty) {
      _projectId = _customProjectId;
      return;
    }

    // Prioritas 1: isi JSON atau base64 dari variabel lingkungan FCM_SERVICE_ACCOUNT_JSON.
    final rawJsonConfig =
        (_explicitJson ?? _readConfigValue('FCM_SERVICE_ACCOUNT_JSON')).trim();
    if (rawJsonConfig.isNotEmpty) {
      try {
        final rawJson = _decodeJsonOrBase64(rawJsonConfig);
        _applyServiceAccountJson(rawJson);
      } catch (_) {
        // Jangan cetak isi kunci atau pesan exception karena dapat mengandung bagian kunci.
        _disableWithWarning(
          'Gagal membaca konfigurasi FCM_SERVICE_ACCOUNT_JSON. '
          'Push notification dinonaktifkan.',
        );
      }
      return;
    }

    // Prioritas 2: jalur file dari FCM_SERVICE_ACCOUNT_PATH.
    final path =
        (_explicitPath ?? _readConfigValue('FCM_SERVICE_ACCOUNT_PATH')).trim();
    if (path.isEmpty) {
      _disableWithWarning(
        'FCM_SERVICE_ACCOUNT_JSON dan FCM_SERVICE_ACCOUNT_PATH kosong. '
        'Push notification dinonaktifkan.',
      );
      return;
    }

    final file = File(path);
    if (!file.existsSync()) {
      _disableWithWarning(
        'File service account FCM tidak ditemukan di "$path". '
        'Push notification dinonaktifkan.',
      );
      return;
    }

    try {
      final rawJson = file.readAsStringSync();
      _applyServiceAccountJson(rawJson);
    } catch (_) {
      _disableWithWarning(
        'Gagal membaca konfigurasi service account FCM. '
        'Push notification dinonaktifkan.',
      );
    }
  }

  /// Mendeteksi otomatis apakah [rawInput] berupa JSON langsung atau base64,
  /// lalu mengembalikan string JSON hasil dekode.
  static String _decodeJsonOrBase64(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.startsWith('{')) {
      return trimmed;
    }

    final compact = trimmed.replaceAll(RegExp(r'\s+'), '');
    final bytes = base64Decode(base64.normalize(compact));
    return utf8.decode(bytes);
  }

  void _applyServiceAccountJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      _disableWithWarning(
        'Format JSON service account FCM tidak valid. '
        'Push notification dinonaktifkan.',
      );
      return;
    }

    final projectId = decoded['project_id'];
    if (projectId is! String || projectId.trim().isEmpty) {
      _disableWithWarning(
        'Field project_id pada service account FCM tidak ditemukan. '
        'Push notification dinonaktifkan.',
      );
      return;
    }

    _credentials = _credentialsParser != null
        ? _credentialsParser(decoded)
        : ServiceAccountCredentials.fromJson(decoded);
    _projectId = projectId.trim();
  }

  Future<http.Client> _getOrCreateAuthClient() {
    if (_authClientFuture != null) {
      return _authClientFuture!;
    }

    if (_customAuthClientFactory != null) {
      _authClientFuture = _customAuthClientFactory();
      return _authClientFuture!;
    }

    _authClientFuture = clientViaServiceAccount(
      _credentials!,
      const [_fcmScope],
      baseClient: _baseHttpClient,
    );
    return _authClientFuture!;
  }

  void _disableWithWarning(String message) {
    _disabled = true;
    if (!_warnedDisabled) {
      _warnedDisabled = true;
      // ignore: avoid_print
      print('[FcmService] PERINGATAN: $message');
    }
  }

  static bool _isUnregisteredResponse(String responseBody) {
    try {
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) return false;
      final error = decoded['error'];
      if (error is! Map<String, dynamic>) return false;

      if (error['status'] == 'UNREGISTERED') return true;

      final details = error['details'];
      if (details is List) {
        for (final item in details) {
          if (item is Map<String, dynamic>) {
            if (item['errorCode'] == 'UNREGISTERED' ||
                item['status'] == 'UNREGISTERED') {
              return true;
            }
          }
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Membaca nilai konfigurasi [key] dari `.env` di folder kerja,
  /// lalu `Platform.environment`.
  static String _readConfigValue(String key) {
    final env = _loadEnv();
    final fromEnvFile = env[key]?.trim();
    if (fromEnvFile != null && fromEnvFile.isNotEmpty) {
      return fromEnvFile;
    }

    final fromOsEnv = Platform.environment[key]?.trim();
    if (fromOsEnv != null && fromOsEnv.isNotEmpty) {
      return fromOsEnv;
    }

    return '';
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
