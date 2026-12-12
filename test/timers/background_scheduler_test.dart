import 'dart:async';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/fcm/fcm_service.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/timers/background_scheduler.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockDatabase extends Mock implements Database {}

class _MockPlatformClient extends Mock implements PlatformClient {}

class _MockFcmService extends Mock implements FcmService {}

void main() {
  group('TimerConfig.fromEnv', () {
    test('memakai nilai bawaan saat tidak ada variabel env', () {
      final config = TimerConfig.fromEnv(
        envFileValues: const {},
        osEnv: const {},
      );

      expect(config.enabled, isTrue);
      expect(config.intervalSeconds, TimerConfig.defaultIntervalSeconds);
      expect(
        config.orderStatusDelaySeconds,
        TimerConfig.defaultOrderStatusDelaySeconds,
      );
    });

    test('memprioritaskan nilai dari .env dibanding OS environment', () {
      final config = TimerConfig.fromEnv(
        envFileValues: const {
          'TIMER_ENABLED': 'false',
          'TIMER_INTERVAL_SECONDS': '15',
          'ORDER_STATUS_DELAY_SECONDS': '45',
        },
        osEnv: const {
          'TIMER_ENABLED': 'true',
          'TIMER_INTERVAL_SECONDS': '99',
          'ORDER_STATUS_DELAY_SECONDS': '99',
        },
      );

      expect(config.enabled, isFalse);
      expect(config.intervalSeconds, 15);
      expect(config.orderStatusDelaySeconds, 45);
    });

    test('menolak angka <= 0 atau bukan angka dan fallback ke default', () {
      final config = TimerConfig.fromEnv(
        envFileValues: const {
          'TIMER_ENABLED': '0',
          'TIMER_INTERVAL_SECONDS': '0',
          'ORDER_STATUS_DELAY_SECONDS': '-5',
        },
        osEnv: const {},
      );

      expect(config.enabled, isFalse);
      expect(config.intervalSeconds, TimerConfig.defaultIntervalSeconds);
      expect(
        config.orderStatusDelaySeconds,
        TimerConfig.defaultOrderStatusDelaySeconds,
      );
    });
  });

  group('BackgroundScheduler', () {
    TimerJobContext buildContext(TimerConfig config) {
      return TimerJobContext(
        db: _MockDatabase(),
        platformClient: _MockPlatformClient(),
        fcmService: _MockFcmService(),
        config: config,
      );
    }

    test('menjalankan semua job secara berurutan', () async {
      const config = TimerConfig();
      final executed = <String>[];
      final scheduler = BackgroundScheduler(
        config: config,
        contextProvider: () => buildContext(config),
        jobs: [
          BackgroundJob(
            name: 'job_a',
            run: (_) async => executed.add('job_a'),
          ),
          BackgroundJob(
            name: 'job_b',
            run: (_) async => executed.add('job_b'),
          ),
        ],
        logger: (_) {},
      );

      final ran = await scheduler.runOnce();
      expect(ran, isTrue);
      expect(executed, ['job_a', 'job_b']);
      expect(scheduler.isRunning, isFalse);
    });

    test('mengisolasi error per job agar job berikutnya tetap jalan', () async {
      const config = TimerConfig();
      final executed = <String>[];
      final logs = <String>[];

      final scheduler = BackgroundScheduler(
        config: config,
        contextProvider: () => buildContext(config),
        jobs: [
          BackgroundJob(
            name: 'failing_job',
            run: (_) async {
              executed.add('failing_job');
              throw StateError('Simulasi kegagalan job');
            },
          ),
          BackgroundJob(
            name: 'healthy_job',
            run: (_) async => executed.add('healthy_job'),
          ),
        ],
        logger: logs.add,
      );

      final ran = await scheduler.runOnce();
      expect(ran, isTrue);
      expect(executed, ['failing_job', 'healthy_job']);
      expect(
        logs.any((line) => line.contains('Job "failing_job" error')),
        isTrue,
      );
    });

    test('pengaman anti-tumpuk melewati tick saat putaran masih berjalan',
        () async {
      const config = TimerConfig();
      final gate = Completer<void>();
      var runCount = 0;

      final scheduler = BackgroundScheduler(
        config: config,
        contextProvider: () => buildContext(config),
        jobs: [
          BackgroundJob(
            name: 'slow_job',
            run: (_) async {
              runCount++;
              await gate.future;
            },
          ),
        ],
        logger: (_) {},
      );

      final firstRun = scheduler.runOnce();
      expect(scheduler.isRunning, isTrue);

      final secondRun = await scheduler.runOnce();
      expect(secondRun, isFalse);
      expect(runCount, 1);

      gate.complete();
      expect(await firstRun, isTrue);
      expect(scheduler.isRunning, isFalse);
    });

    test('start() mematuhi enabled=false dan aman dipanggil berulang kali', () {
      final disabledScheduler = BackgroundScheduler(
        config: const TimerConfig(enabled: false),
        contextProvider: () => buildContext(const TimerConfig(enabled: false)),
        jobs: const [],
        logger: (_) {},
      )..start();
      expect(disabledScheduler.isStarted, isFalse);

      final enabledScheduler = BackgroundScheduler(
        config: const TimerConfig(intervalSeconds: 60),
        contextProvider: () => buildContext(
          const TimerConfig(intervalSeconds: 60),
        ),
        jobs: const [],
        logger: (_) {},
      );
      addTearDown(enabledScheduler.stop);

      enabledScheduler
        ..start()
        ..start();
      expect(enabledScheduler.isStarted, isTrue);

      enabledScheduler.stop();
      expect(enabledScheduler.isStarted, isFalse);
    });
  });
}
