/// Kategori laporan yang diterima oleh `POST /reports`.
const Set<String> kValidReportCategories = {
  'Pesanan & Pengiriman Bahan',
  'Pembayaran',
  'Akun',
  'Lainnya',
};

/// Payload laporan yang sudah lolos validasi.
class ValidatedReportInput {
  /// Membuat [ValidatedReportInput].
  const ValidatedReportInput({
    required this.category,
    required this.title,
    required this.description,
  });

  /// Kategori laporan.
  final String category;

  /// Judul laporan.
  final String title;

  /// Deskripsi laporan.
  final String description;
}

/// Hasil validasi body `POST /reports`.
class ReportValidationResult {
  /// Membuat hasil validasi sukses.
  const ReportValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal dengan [errorMessage].
  const ReportValidationResult.failure(this.errorMessage) : data = null;

  /// Data tervalidasi jika sukses, atau null jika gagal.
  final ValidatedReportInput? data;

  /// Pesan kesalahan bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai true jika validasi berhasil.
  bool get isValid => data != null;
}

/// Memvalidasi kategori, judul, dan deskripsi body `POST /reports`.
ReportValidationResult validateCreateReportBody(Map<String, dynamic> body) {
  final rawCategory = body['category'];
  if (rawCategory is! String ||
      !kValidReportCategories.contains(rawCategory)) {
    return const ReportValidationResult.failure(
      'Kategori harus Pesanan & Pengiriman Bahan, Pembayaran, Akun, atau Lainnya.',
    );
  }

  final rawTitle = body['title'];
  if (rawTitle is! String) {
    return const ReportValidationResult.failure('Judul laporan wajib diisi.');
  }
  final title = rawTitle.trim();
  final titleLength = title.runes.length;
  if (titleLength < 10 || titleLength > 50) {
    return const ReportValidationResult.failure(
      'Judul laporan harus terdiri dari 10 sampai 50 karakter.',
    );
  }

  final rawDescription = body['description'];
  if (rawDescription is! String) {
    return const ReportValidationResult.failure(
      'Deskripsi laporan wajib diisi.',
    );
  }
  final description = rawDescription.trim();
  final descriptionLength = description.runes.length;
  if (descriptionLength < 20 || descriptionLength > 300) {
    return const ReportValidationResult.failure(
      'Deskripsi laporan harus terdiri dari 20 sampai 300 karakter.',
    );
  }

  return ReportValidationResult.success(
    ValidatedReportInput(
      category: rawCategory,
      title: title,
      description: description,
    ),
  );
}

/// Mengubah timestamp MySQL menjadi ISO 8601 dengan offset tetap `+07:00`.
String formatReportTimestamp(String? rawTimestamp) {
  if (rawTimestamp == null || rawTimestamp.isEmpty) return '';

  final normalized = rawTimestamp.replaceFirst(' ', 'T');
  final parsed = DateTime.tryParse(normalized);
  if (parsed == null) return rawTimestamp;

  final hasExplicitZone =
      RegExp(r'(?:Z|[+-]\d{2}:\d{2})$', caseSensitive: false)
          .hasMatch(normalized);
  final timestamp = hasExplicitZone
      ? parsed.toUtc().add(const Duration(hours: 7))
      : parsed;

  final year = timestamp.year.toString().padLeft(4, '0');
  final month = timestamp.month.toString().padLeft(2, '0');
  final day = timestamp.day.toString().padLeft(2, '0');
  final hour = timestamp.hour.toString().padLeft(2, '0');
  final minute = timestamp.minute.toString().padLeft(2, '0');
  final second = timestamp.second.toString().padLeft(2, '0');
  final fraction = timestamp.millisecond == 0
      ? ''
      : '.${timestamp.millisecond.toString().padLeft(3, '0')}';

  return '$year-$month-${day}T$hour:$minute:$second$fraction+07:00';
}

/// Mengubah baris `cookbox_app.reports` (`row.assoc()`) ke format kontrak API.
Map<String, dynamic> reportMapToJson(Map<String, String?> row) {
  final rawAdminReply = row['admin_reply'];
  final rawRepliedAt = row['replied_at'];
  final rawPhotoUrl = row['photo_url']?.trim();
  return {
    'id': row['report_code'] ?? '',
    'category': row['category'] ?? '',
    'title': row['title'] ?? '',
    'description': row['description'] ?? '',
    'status': row['status'] ?? '',
    'adminReply':
        rawAdminReply == null || rawAdminReply.isEmpty ? null : rawAdminReply,
    'repliedAt': rawRepliedAt == null || rawRepliedAt.isEmpty
        ? null
        : formatReportTimestamp(rawRepliedAt),
    'createdAt': formatReportTimestamp(row['created_at']),
    'photoUrl':
        rawPhotoUrl == null || rawPhotoUrl.isEmpty ? null : rawPhotoUrl,
  };
}
