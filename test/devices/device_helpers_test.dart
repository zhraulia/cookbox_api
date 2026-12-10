import 'package:cookbox_api/utils/device_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('validateRegisterDeviceBody', () {
    test('menolak deviceId kosong atau hanya spasi', () {
      expect(validateRegisterDeviceBody({'deviceId': ''}).isValid, isFalse);
      expect(validateRegisterDeviceBody({'deviceId': '   '}).isValid, isFalse);
    });

    test('menolak deviceId lebih dari 255 karakter dan menerima tepat 255', () {
      final tooLong = 'a' * 256;
      expect(
        validateRegisterDeviceBody({'deviceId': tooLong}).isValid,
        isFalse,
      );

      final exactMax = 'a' * 255;
      final res = validateRegisterDeviceBody({'deviceId': exactMax});
      expect(res.isValid, isTrue);
      expect(res.data!.deviceId, exactMax);
    });

    test('menolak deviceId jika tidak ada atau bukan String', () {
      for (final bad in [null, 12345, true, <String>[]]) {
        expect(
          validateRegisterDeviceBody({'deviceId': bad}).isValid,
          isFalse,
          reason: 'deviceId $bad harus ditolak',
        );
      }
      expect(validateRegisterDeviceBody(<String, dynamic>{}).isValid, isFalse);
    });

    test('menolak platform yang tidak valid', () {
      for (final badPlatform in ['windows', 'linux', '', 123]) {
        final res = validateRegisterDeviceBody({
          'deviceId': 'fcm-token-123',
          'platform': badPlatform,
        });
        expect(
          res.isValid,
          isFalse,
          reason: 'platform $badPlatform harus ditolak',
        );
      }
    });

    test('menggunakan platform default android bila tidak dikirim atau null',
        () {
      final withoutPlatform = validateRegisterDeviceBody({
        'deviceId': 'fcm-token-123',
      });
      expect(withoutPlatform.isValid, isTrue);
      expect(withoutPlatform.data!.platform, 'android');

      final nullPlatform = validateRegisterDeviceBody({
        'deviceId': 'fcm-token-123',
        'platform': null,
      });
      expect(nullPlatform.isValid, isTrue);
      expect(nullPlatform.data!.platform, 'android');
    });

    test('menerima platform valid (android, ios, web) dan men-trim deviceId',
        () {
      for (final platform in ['android', 'ios', 'web']) {
        final res = validateRegisterDeviceBody({
          'deviceId': '  fcm-token-abc  ',
          'platform': platform,
        });
        expect(res.isValid, isTrue);
        expect(res.data!.deviceId, 'fcm-token-abc');
        expect(res.data!.platform, platform);
      }
    });
  });
}
