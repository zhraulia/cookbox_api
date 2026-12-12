import 'dart:async';
import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/timers/jobs/order_status_job.dart';
import 'package:cookbox_api/timers/jobs/report_reply_job.dart';
import 'package:cookbox_api/timers/jobs/umkm_updates_job.dart';

/// Konfigurasi interval dan perilaku background timer `cookbox_api`.
class TimerConfig {
  /// Membuat [TimerConfig] secara eksplisit.
  const TimerConfig({
    this.enabled = true,
    this.intervalSeconds = defaultIntervalSeconds,
    this.orderStatusDelaySeconds = defaultOrderStatusDelaySeconds,
  });

  /// Membaca konfigurasi timer dari file `.env` lalu OS environment.
  ///
  /// Parameter opsional [envFileValues] dan [osEnv] disediakan untuk pengujian.
  factory TimerConfig.fromEnv({
    Map<String, String>? envFileValues,
    Map<String, String>? osEnv,
  }) {
    final env = envFileValues ?? _loadEnvFile();
    final systemEnv = osEnv ?? Platform.environment;

    String? readVar(String key) {
      final fromFile = env[key]?.trim();
      if (fromFile != null && fromFile.isNotEmpty) return fromFile;
      final fromOs = systemEnv[key]?.trim();
      if (fromOs != null && fromOs.isNotEmpty) return fromOs;
      return null;
    }

    final rawEnabled = readVar('TIMER_ENABLED')?.toLowerCase();
    final enabled = rawEnabled != 'false' && rawEnabled != '0';

    final intervalSeconds = _parsePositiveInt(
      readVar('TIMER_INTERVAL_SECONDS'),
      fallback: defaultIntervalSeconds,
    );
    final orderStatusDelaySeconds = _parsePositiveInt(
      readVar('ORDER_STATUS_DELAY_SECONDS'),
      fallback: defaultOrderStatusDelaySeconds,
    );

    return TimerConfig(
      enabled: enabled,
      intervalSeconds: intervalSeconds,
      orderStatusDelaySeconds: orderStatusDelaySeconds,
    );
  }

  /// Jeda bawaan antar-putaran scheduler (detik).
  static const int defaultIntervalSeconds = 10;

  /// Lama minimum pesanan bertahan di satu status sebelum naik (detik).
  static const int defaultOrderStatusDelaySeconds = 30;

  /// Menentukan apakah scheduler dijalankan saat server menyala.
  final bool enabled;

  /// Interval pengecekan scheduler dalam detik (minimal 1).
  final int intervalSeconds;

  /// Lama jeda transisi status pesanan (`dikemas` -> `dikirim` -> `selesai`).
  final int orderStatusDelaySeconds;

  /// Interval scheduler sebagai [Duration].
  Duration get interval => Duration(seconds: intervalSeconds);

  static int _parsePositiveInt(String? raw, {required int fallback}) {
    if (raw == null || raw.isEmpty) return fallback;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1) return fallback;
    return parsed;
  }

  static Map<String, String> _loadEnvFile() {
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

/// Konteks bersama yang disediakan scheduler untuk seluruh job timer modul.
class TimerJobContext {
  /// Membuat [TimerJobContext].
  const TimerJobContext({
    required this.db,
    required this.platformClient,
    required this.fcmService,
    required this.config,
  });

  /// Koneksi pool ke database `cookbox_app`.
  final Database db;

  /// Client HTTP untuk membaca data katalog/promo dari `umkm_platform_api`.
  final PlatformClient platformClient;

  /// Layanan pengiriman push notification FCM v1.
  final FcmService fcmService;

  /// Konfigurasi timer yang sedang aktif.
  final TimerConfig config;
}

/// Fungsi tunggal untuk menjalankan satu job terjadwal.
typedef BackgroundJobRunner = Future<void> Function(TimerJobContext context);

/// Definisi satu job berkala yang didaftarkan pada [BackgroundScheduler].
class BackgroundJob {
  /// Membuat [BackgroundJob] dengan nama unik dan fungsi [run].
  const BackgroundJob({
    required this.name,
    required this.run,
  });

  /// Nama job untuk kebutuhan pencatatan log.
  final String name;

  /// Logika utama job yang dijalankan di dalam blok `try/catch` terpisah.
  final BackgroundJobRunner run;
}

/// Kerangka scheduler timer bersama untuk seluruh modul `cookbox_api`.
///
/// Menjalankan satu [Timer.periodic] untuk seluruh job (M3, M1/M4, M5),
/// dilengkapi pengaman anti-tumpuk (`_isRunning`) dan isolasi error per job
/// agar kegagalan satu modul tidak menghentikan modul lainnya.
class BackgroundScheduler {
  /// Membuat instance [BackgroundScheduler].
  BackgroundScheduler({
    required this.config,
    required TimerJobContext Function() contextProvider,
    required List<BackgroundJob> jobs,
    void Function(String message)? logger,
  })  : _contextProvider = contextProvider,
        _jobs = List<BackgroundJob>.unmodifiable(jobs),
        _logger = logger ?? _defaultLogger;

  factory BackgroundScheduler._default() {
    final config = TimerConfig.fromEnv();
    PlatformClient? sharedPlatformClient;

    return BackgroundScheduler(
      config: config,
      contextProvider: () => TimerJobContext(
        db: Database.instance,
        platformClient: sharedPlatformClient ??= PlatformClient(),
        fcmService: FcmService.instance,
        config: config,
      ),
      jobs: const [
        BackgroundJob(
          name: 'order_status',
          run: runOrderStatusJob,
        ),
        BackgroundJob(
          name: 'umkm_updates',
          run: runUmkmUpdatesJob,
        ),
        BackgroundJob(
          name: 'report_reply',
          run: runReportReplyJob,
        ),
      ],
    );
  }

  /// Satu instance bersama yang dijalankan saat server Dart Frog mulai hidup
  /// (diinisialisasi secara malas saat pertama kali diakses).
  static final BackgroundScheduler instance = BackgroundScheduler._default();

  /// Konfigurasi aktif milik scheduler.
  final TimerConfig config;

  final TimerJobContext Function() _contextProvider;
  final List<BackgroundJob> _jobs;
  final void Function(String message) _logger;

  Timer? _timer;
  bool _isRunning = false;
  bool _didAttemptStart = false;

  /// Bernilai true jika salah satu putaran scheduler sedang berjalan.
  bool get isRunning => _isRunning;

  /// Bernilai true jika [Timer.periodic] sedang aktif.
  bool get isStarted => _timer != null;

  /// Menyalakan scheduler secara idempoten (aman dipanggil lebih dari sekali).
  void start() {
    if (_didAttemptStart) return;
    _didAttemptStart = true;

    if (!config.enabled) {
      _logger('[Scheduler] Timer dinonaktifkan (TIMER_ENABLED=false).');
      return;
    }

    _timer = Timer.periodic(
      config.interval,
      (_) => unawaited(runOnce()),
    );
    _logger(
      '[Scheduler] Aktif setiap ${config.intervalSeconds} detik '
      '(orderStatusDelay=${config.orderStatusDelaySeconds}s, '
      'jobs=${_jobs.map((j) => j.name).join(', ')}).',
    );
  }

  /// Menjalankan satu putaran seluruh job secara berurutan dengan pengaman
  /// anti-tumpuk dan `try/catch` terpisah per job.
  ///
  /// Mengembalikan `false` jika putaran dilewati karena putaran sebelumnya
  /// belum selesai atau konteks gagal disiapkan.
  Future<bool> runOnce() async {
    if (_isRunning) {
      _logger(
        '[Scheduler] Putaran sebelumnya masih berjalan, melewati tick ini.',
      );
      return false;
    }

    _isRunning = true;
    try {
      final jobContext = _contextProvider();
      for (final job in _jobs) {
        try {
          await job.run(jobContext);
        } on Object catch (e, st) {
          _logger('[Scheduler] Job "${job.name}" error: $e');
          _logger('$st');
        }
      }
      return true;
    } on Object catch (e, st) {
      _logger('[Scheduler] Gagal menyiapkan konteks scheduler: $e');
      _logger('$st');
      return false;
    } finally {
      _isRunning = false;
    }
  }

  /// Menghentikan timer berkala yang sedang aktif.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _didAttemptStart = false;
  }

  static void _defaultLogger(String message) {
    // ignore: avoid_print
    print(message);
  }
}
