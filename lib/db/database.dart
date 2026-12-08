import 'dart:async';
import 'dart:io';
import 'package:mysql_client/mysql_client.dart';

/// Pengelola koneksi pool ke database MySQL `umkm_platform`.
class Database {
  Database._(this._pool);

  final MySQLConnectionPool _pool;
  static Database? _instance;

  /// Mengambil satu instance pool yang sama agar koneksi tidak dibuat berulang.
  static Database get instance => _instance ??= Database._fromEnv();

  /// Membuat pool koneksi dengan konfigurasi dari file `.env` atau environment.
  factory Database._fromEnv() {
    final env = _loadEnv();
    readJwtSecret();

    // Gunakan nilai dari .env / OS environment, atau default Laragon lokal.
    final host = env['DB_HOST'] ?? Platform.environment['DB_HOST'] ?? '127.0.0.1';
    final portStr = env['DB_PORT'] ?? Platform.environment['DB_PORT'] ?? '3306';
    final port = int.tryParse(portStr) ?? 3306;
    final user = env['DB_USER'] ?? Platform.environment['DB_USER'] ?? 'root';
    final password =
        env['DB_PASSWORD'] ?? Platform.environment['DB_PASSWORD'] ?? '';
    final dbName =
        env['DB_NAME'] ?? Platform.environment['DB_NAME'] ?? 'umkm_platform';
    final secureStr =
        env['DB_SECURE'] ?? Platform.environment['DB_SECURE'] ?? 'false';
    final secure = secureStr.toLowerCase() == 'true';

    // Cetak konfigurasi koneksi (tanpa password) untuk debugging.
    // ignore: avoid_print
    print(
      '[Database] Membuka pool koneksi: host=$host, port=$port, user=$user, db=$dbName, secure=$secure',
    );

    final pool = MySQLConnectionPool(
      host: host,
      port: port,
      userName: user,
      password: password,
      maxConnections: 10,
      databaseName: dbName,
      secure: secure,
      collation: 'utf8mb4_unicode_ci',
    );

    return Database._(pool);
  }

  /// Membaca `JWT_SECRET` dari file `.env` atau OS environment.
  /// Melempar [StateError] jika `JWT_SECRET` tidak ada atau kosong.
  static String readJwtSecret() {
    final env = _loadEnv();
    final secret =
        (env['JWT_SECRET'] ?? Platform.environment['JWT_SECRET'] ?? '').trim();
    if (secret.isEmpty) {
      throw StateError(
        'JWT_SECRET tidak ditemukan atau kosong. '
        'Pastikan JWT_SECRET diisi di file .env atau environment variable.',
      );
    }
    return secret;
  }

  /// Menjalankan query SQL dengan parameter binding agar aman dari SQL injection.
  Future<IResultSet> execute(
    String query, [
    Map<String, dynamic>? params,
  ]) async {
    try {
      return await _pool.execute(query, params);
    } catch (e, st) {
      // ignore: avoid_print
      print('[Database.execute] Error: $e');
      // ignore: avoid_print
      print(st);
      rethrow;
    }
  }

  /// Menjalankan beberapa query di dalam satu transaksi MySQL (`COMMIT` / `ROLLBACK`).
  Future<T> transactional<T>(
    FutureOr<T> Function(MySQLConnection conn) callback,
  ) async {
    try {
      return await _pool.transactional(callback);
    } catch (e, st) {
      // ignore: avoid_print
      print('[Database.transactional] Error: $e');
      // ignore: avoid_print
      print(st);
      rethrow;
    }
  }

  /// Menutup seluruh koneksi di dalam pool.
  Future<void> close() => _pool.close();

  /// Membaca pasangan key=value sederhana dari file `.env` di root project.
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
