import 'dart:convert';

/// Daftar jenis promo yang diizinkan saat mengikuti UMKM.
const Set<String> kValidPromoTypes = {
  'Diskon',
  'Produk Baru',
  'Paket Hemat',
};

/// Batas persentase minimal diskon untuk jenis promo `'Diskon'`.
const int kMinDiscountPercent = 15;

/// Batas persentase maksimal diskon untuk jenis promo `'Diskon'`.
const int kMaxDiscountPercent = 80;

/// Payload `PUT /follows/{umkmId}` yang sudah lolos validasi.
class ValidatedFollowInput {
  /// Membuat [ValidatedFollowInput].
  const ValidatedFollowInput({
    required this.types,
    required this.minDiscount,
  });

  /// Daftar jenis promo yang dipilih (minimal 1, tanpa duplikat).
  final List<String> types;

  /// Minimal persentase diskon (15..80) jika `'Diskon'` dipilih, atau `null`.
  final int? minDiscount;
}

/// Hasil validasi body `PUT /follows/{umkmId}`.
class FollowValidationResult {
  /// Membuat hasil validasi sukses.
  const FollowValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal dengan [errorMessage].
  const FollowValidationResult.failure(this.errorMessage) : data = null;

  /// Data tervalidasi jika sukses, atau `null` jika gagal.
  final ValidatedFollowInput? data;

  /// Pesan kesalahan bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai `true` jika validasi berhasil.
  bool get isValid => data != null;
}

/// Memvalidasi isi objek JSON untuk `PUT /follows/{umkmId}`.
FollowValidationResult validateFollowBody(Map<String, dynamic> body) {
  final rawTypes = body['types'];
  if (rawTypes is! List || rawTypes.isEmpty) {
    return const FollowValidationResult.failure(
      'types wajib diisi minimal 1 jenis promo.',
    );
  }

  final seenTypes = <String>{};
  final validatedTypes = <String>[];

  for (final item in rawTypes) {
    if (item is! String) {
      return const FollowValidationResult.failure(
        'Setiap jenis promo harus berupa string.',
      );
    }
    if (!kValidPromoTypes.contains(item)) {
      return const FollowValidationResult.failure(
        'Jenis promo harus salah satu dari: '
        'Diskon, Produk Baru, atau Paket Hemat.',
      );
    }
    if (!seenTypes.add(item)) {
      return const FollowValidationResult.failure(
        'types tidak boleh mengandung jenis promo duplikat.',
      );
    }
    validatedTypes.add(item);
  }

  int? minDiscount;
  if (seenTypes.contains('Diskon')) {
    final rawMinDiscount = body['minDiscount'];
    if (rawMinDiscount is! int ||
        rawMinDiscount < kMinDiscountPercent ||
        rawMinDiscount > kMaxDiscountPercent) {
      return const FollowValidationResult.failure(
        'minDiscount wajib berupa bilangan bulat antara 15 sampai 80 '
        'jika Diskon dipilih.',
      );
    }
    minDiscount = rawMinDiscount;
  }

  return FollowValidationResult.success(
    ValidatedFollowInput(
      types: List<String>.unmodifiable(validatedTypes),
      minDiscount: minDiscount,
    ),
  );
}

/// Mengurai kolom JSON `promo_types` dari database menjadi `List<String>`.
List<String> parsePromoTypes(String? rawPromoTypes) {
  if (rawPromoTypes == null || rawPromoTypes.trim().isEmpty) {
    return <String>[];
  }

  try {
    final decoded = jsonDecode(rawPromoTypes);
    if (decoded is! List) return <String>[];
    return decoded.whereType<String>().toList();
  } on FormatException {
    return <String>[];
  }
}

/// Mengubah [ValidatedFollowInput] dan [umkmId] menjadi JSON kontrak API.
Map<String, dynamic> followInputToJson({
  required int umkmId,
  required ValidatedFollowInput input,
}) {
  return {
    'umkmId': umkmId.toString(),
    'types': List<String>.from(input.types),
    'minDiscount': input.minDiscount,
  };
}

/// Mengubah satu baris `cookbox_app.follows` (dari `row.assoc()`) menjadi
/// objek JSON `{umkmId, types, minDiscount}` sesuai kontrak API.
Map<String, dynamic> followMapToJson(Map<String, String?> row) {
  final rawMinDiscount = row['min_discount'];
  final minDiscount = (rawMinDiscount == null || rawMinDiscount.isEmpty)
      ? null
      : int.tryParse(rawMinDiscount);

  return {
    'umkmId': row['umkm_id'] ?? '',
    'types': parsePromoTypes(row['promo_types']),
    'minDiscount': minDiscount,
  };
}
