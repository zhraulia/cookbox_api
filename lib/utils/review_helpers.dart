import 'dart:io';
import 'dart:math';

import 'package:dart_frog/dart_frog.dart';

/// Nilai rating ulasan minimum yang diizinkan sesuai kontrak API.
const int kReviewMinRating = 1;

/// Nilai rating ulasan maksimum yang diizinkan sesuai kontrak API.
const int kReviewMaxRating = 5;

/// Panjang minimum komentar ulasan setelah di-trim (opsional / boleh kosong).
const int kReviewMinCommentLength = 0;

/// Panjang maksimum komentar ulasan setelah di-trim.
const int kReviewMaxCommentLength = 500;

/// Ukuran maksimum file foto ulasan dalam byte (5 MB).
const int kReviewMaxPhotoBytes = 5 * 1024 * 1024;

/// Prefix URL relatif untuk foto ulasan yang disimpan di folder `public/`.
const String kReviewUploadsUrlPrefix = '/uploads/reviews/';

/// Path folder lokal penyimpanan foto ulasan di dalam proyek `cookbox_api`.
const String kReviewUploadsDirPath = 'public/uploads/reviews';

/// Input teks ulasan yang telah lolos validasi.
class ValidatedReviewInput {
  /// Membuat [ValidatedReviewInput].
  const ValidatedReviewInput({
    required this.rating,
    required this.comment,
    this.removePhoto = false,
  });

  /// Rating bintang 1 sampai 5.
  final int rating;

  /// Komentar ulasan yang sudah di-trim (opsional, maksimal 500 karakter).
  final String comment;

  /// Penanda opsional saat `PUT` untuk menghapus foto ulasan lama.
  final bool removePhoto;
}

/// Hasil validasi body ulasan (`rating`, `comment`, `removePhoto`).
class ReviewValidationResult {
  /// Membuat hasil validasi sukses.
  const ReviewValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal dengan [errorMessage].
  const ReviewValidationResult.failure(this.errorMessage) : data = null;

  /// Data tervalidasi jika sukses, atau null jika gagal.
  final ValidatedReviewInput? data;

  /// Pesan error bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai true jika validasi berhasil.
  bool get isValid => data != null;
}

/// Foto ulasan yang telah lolos validasi ukuran dan format file.
class ValidatedReviewPhoto {
  /// Membuat [ValidatedReviewPhoto].
  const ValidatedReviewPhoto({
    required this.bytes,
    required this.extension,
  });

  /// Isi byte mentah gambar.
  final List<int> bytes;

  /// Ekstensi terverifikasi (`jpg`, `png`, atau `webp`).
  final String extension;
}

/// Hasil validasi byte foto ulasan.
class ReviewPhotoValidationResult {
  /// Membuat hasil validasi foto sukses.
  const ReviewPhotoValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi foto gagal dengan [errorMessage].
  const ReviewPhotoValidationResult.failure(this.errorMessage) : data = null;

  /// Foto tervalidasi jika sukses, atau null jika gagal.
  final ValidatedReviewPhoto? data;

  /// Pesan error bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai true jika foto valid.
  bool get isValid => data != null;
}

/// Memvalidasi objek JSON untuk `POST` / `PUT /orders/{id}/review`.
ReviewValidationResult validateReviewJsonBody(Map<String, dynamic> body) {
  final rawRating = body['rating'];
  if (rawRating is! int ||
      rawRating < kReviewMinRating ||
      rawRating > kReviewMaxRating) {
    return const ReviewValidationResult.failure(
      'Rating harus berupa bilangan bulat antara 1 sampai 5.',
    );
  }

  final rawComment = body['comment'];
  if (rawComment != null && rawComment is! String) {
    return const ReviewValidationResult.failure(
      'Komentar ulasan harus berupa teks maksimal 500 karakter.',
    );
  }
  final trimmedComment = (rawComment as String? ?? '').trim();
  if (trimmedComment.length < kReviewMinCommentLength ||
      trimmedComment.length > kReviewMaxCommentLength) {
    return const ReviewValidationResult.failure(
      'Komentar ulasan maksimal 500 karakter.',
    );
  }

  final rawRemovePhoto = body['removePhoto'];
  var removePhoto = false;
  if (rawRemovePhoto != null) {
    if (rawRemovePhoto is! bool) {
      return const ReviewValidationResult.failure(
        'removePhoto harus berupa nilai boolean.',
      );
    }
    removePhoto = rawRemovePhoto;
  }

  return ReviewValidationResult.success(
    ValidatedReviewInput(
      rating: rawRating,
      comment: trimmedComment,
      removePhoto: removePhoto,
    ),
  );
}

/// Memvalidasi field teks dari `multipart/form-data` untuk ulasan.
ReviewValidationResult validateReviewFormFields(Map<String, String> fields) {
  final rawRating = (fields['rating'] ?? '').trim();
  if (!RegExp(r'^\d+$').hasMatch(rawRating)) {
    return const ReviewValidationResult.failure(
      'Rating harus berupa bilangan bulat antara 1 sampai 5.',
    );
  }
  final parsedRating = int.tryParse(rawRating);
  if (parsedRating == null ||
      parsedRating < kReviewMinRating ||
      parsedRating > kReviewMaxRating) {
    return const ReviewValidationResult.failure(
      'Rating harus berupa bilangan bulat antara 1 sampai 5.',
    );
  }

  final trimmedComment = (fields['comment'] ?? '').trim();
  if (trimmedComment.length < kReviewMinCommentLength ||
      trimmedComment.length > kReviewMaxCommentLength) {
    return const ReviewValidationResult.failure(
      'Komentar ulasan maksimal 500 karakter.',
    );
  }

  final rawRemovePhoto = (fields['removePhoto'] ?? '').trim().toLowerCase();
  var removePhoto = false;
  if (rawRemovePhoto.isNotEmpty) {
    if (rawRemovePhoto == 'true' || rawRemovePhoto == '1') {
      removePhoto = true;
    } else if (rawRemovePhoto == 'false' || rawRemovePhoto == '0') {
      removePhoto = false;
    } else {
      return const ReviewValidationResult.failure(
        'removePhoto harus berupa true atau false.',
      );
    }
  }

  return ReviewValidationResult.success(
    ValidatedReviewInput(
      rating: parsedRating,
      comment: trimmedComment,
      removePhoto: removePhoto,
    ),
  );
}

/// Mendeteksi format gambar (`jpg`, `png`, atau `webp`) dari magic bytes
/// agar validasi tetap aman terhadap ekstensi palsu maupun unggahan web.
String? detectImageExtension(List<int> bytes) {
  // JPEG: FF D8 FF
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpg';
  }

  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'png';
  }

  // WEBP: "RIFF" + 4 byte ukuran + "WEBP"
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }

  return null;
}

/// Memvalidasi isi byte foto ulasan (tidak kosong, <= [maxBytes], dan format
/// gambar JPG/PNG/WEBP yang valid).
ReviewPhotoValidationResult validateReviewPhotoBytes(
  List<int> bytes, {
  int maxBytes = kReviewMaxPhotoBytes,
}) {
  if (bytes.isEmpty) {
    return const ReviewPhotoValidationResult.failure(
      'File foto ulasan tidak boleh kosong.',
    );
  }
  if (bytes.length > maxBytes) {
    return const ReviewPhotoValidationResult.failure(
      'Ukuran foto ulasan maksimal 5 MB.',
    );
  }

  final ext = detectImageExtension(bytes);
  if (ext == null) {
    return const ReviewPhotoValidationResult.failure(
      'Format foto ulasan harus berupa JPG, PNG, atau WEBP.',
    );
  }

  return ReviewPhotoValidationResult.success(
    ValidatedReviewPhoto(bytes: bytes, extension: ext),
  );
}

/// Membaca [file] unggahan secara bertahap dengan batas maksimum [maxBytes].
///
/// Mengembalikan `null` jika ukuran file melebihi [maxBytes] agar pembacaan
/// segera berhenti tanpa menghabiskan memori.
Future<List<int>?> readUploadedFileWithLimit(
  UploadedFile file, {
  int maxBytes = kReviewMaxPhotoBytes,
}) async {
  final buffer = <int>[];
  await for (final chunk in file.openRead()) {
    if (buffer.length + chunk.length > maxBytes) {
      return null;
    }
    buffer.addAll(chunk);
  }
  return buffer;
}

/// Membuat nama file acak yang aman (bebas dari input nama file pengguna).
String generateReviewPhotoFileName({
  required int orderId,
  required String extension,
  DateTime? now,
  Random? random,
}) {
  final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final rng = random ?? Random.secure();
  final randomHex = List<String>.generate(
    8,
    (_) => rng.nextInt(16).toRadixString(16),
  ).join();
  return 'review_${orderId}_${timestamp}_$randomHex.$extension';
}

/// Menyimpan [photo] ke [uploadDirPath] dan mengembalikan URL relatifnya
/// (`/uploads/reviews/<nama_file>`).
Future<String> saveReviewPhoto({
  required int orderId,
  required ValidatedReviewPhoto photo,
  String uploadDirPath = kReviewUploadsDirPath,
  DateTime? now,
  Random? random,
}) async {
  final dir = Directory(uploadDirPath);
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }

  final fileName = generateReviewPhotoFileName(
    orderId: orderId,
    extension: photo.extension,
    now: now,
    random: random,
  );
  final file = File('${dir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(photo.bytes, flush: true);

  return '$kReviewUploadsUrlPrefix$fileName';
}

/// Memetakan [photoUrl] lokal (`/uploads/reviews/...`) menjadi [File] yang
/// aman dari path traversal, atau `null` jika bukan URL unggahan lokal.
File? resolveLocalReviewPhotoFile(
  String? photoUrl, {
  String uploadDirPath = kReviewUploadsDirPath,
}) {
  if (photoUrl == null || !photoUrl.startsWith(kReviewUploadsUrlPrefix)) {
    return null;
  }

  final fileName = photoUrl.substring(kReviewUploadsUrlPrefix.length);
  if (fileName.isEmpty ||
      fileName.contains('..') ||
      !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(fileName)) {
    return null;
  }

  return File('$uploadDirPath${Platform.pathSeparator}$fileName');
}

/// Menghapus file foto ulasan lokal pada disk secara aman (abaikan jika file
/// sudah tidak ada atau berasal dari URL eksternal).
Future<void> deleteLocalReviewPhoto(
  String? photoUrl, {
  String uploadDirPath = kReviewUploadsDirPath,
}) async {
  final file = resolveLocalReviewPhotoFile(
    photoUrl,
    uploadDirPath: uploadDirPath,
  );
  if (file == null) return;

  try {
    if (file.existsSync()) {
      await file.delete();
    }
  } on FileSystemException {
    // Abaikan kegagalan hapus file agar tidak menggagalkan respons utama.
  }
}
