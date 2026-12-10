/// Daftar platform perangkat yang diizinkan untuk notifikasi FCM.
const Set<String> kValidDevicePlatforms = {'android', 'ios', 'web'};

/// Payload `POST /devices` yang sudah lolos validasi.
class ValidatedRegisterDeviceInput {
  /// Membuat [ValidatedRegisterDeviceInput].
  const ValidatedRegisterDeviceInput({
    required this.deviceId,
    required this.platform,
  });

  /// Token/ID unik perangkat FCM (sudah di-trim, 1..255 karakter).
  final String deviceId;

  /// Platform perangkat: `'android'`, `'ios'`, atau `'web'`.
  final String platform;
}

/// Hasil validasi body `POST /devices`.
class DeviceValidationResult {
  /// Membuat hasil validasi sukses.
  const DeviceValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal dengan [errorMessage].
  const DeviceValidationResult.failure(this.errorMessage) : data = null;

  /// Data tervalidasi jika sukses, atau null jika gagal.
  final ValidatedRegisterDeviceInput? data;

  /// Pesan kesalahan bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai true jika validasi berhasil.
  bool get isValid => data != null;
}

/// Memvalidasi isi objek JSON untuk `POST /devices`.
DeviceValidationResult validateRegisterDeviceBody(Map<String, dynamic> body) {
  final rawDeviceId = body['deviceId'];
  if (rawDeviceId is! String) {
    return const DeviceValidationResult.failure(
      'deviceId wajib berupa string.',
    );
  }

  final trimmedDeviceId = rawDeviceId.trim();
  if (trimmedDeviceId.isEmpty) {
    return const DeviceValidationResult.failure(
      'deviceId tidak boleh kosong.',
    );
  }
  if (trimmedDeviceId.length > 255) {
    return const DeviceValidationResult.failure(
      'deviceId maksimal 255 karakter.',
    );
  }

  final rawPlatform = body['platform'];
  var platform = 'android';
  if (rawPlatform != null) {
    if (rawPlatform is! String ||
        !kValidDevicePlatforms.contains(rawPlatform)) {
      return const DeviceValidationResult.failure(
        'platform harus salah satu dari: android, ios, atau web.',
      );
    }
    platform = rawPlatform;
  }

  return DeviceValidationResult.success(
    ValidatedRegisterDeviceInput(
      deviceId: trimmedDeviceId,
      platform: platform,
    ),
  );
}
