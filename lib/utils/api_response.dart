import 'dart:io';
import 'package:dart_frog/dart_frog.dart';

/// Membuat respons error JSON sesuai format standar kontrak API.
Response errorResponse(int statusCode, String code, String message) {
  return Response.json(
    statusCode: statusCode,
    body: {
      'error': {
        'code': code,
        'message': message,
      },
    },
  );
}

/// Respons 400 BAD_REQUEST untuk permintaan yang tidak valid.
Response badRequest([
  String message = 'Permintaan tidak valid.',
  String code = 'BAD_REQUEST',
]) {
  return errorResponse(HttpStatus.badRequest, code, message);
}

/// Respons 401 UNAUTHORIZED untuk permintaan tanpa autentikasi yang sah.
Response unauthorized([
  String message = 'Tidak memiliki otorisasi.',
  String code = 'UNAUTHORIZED',
]) {
  return errorResponse(HttpStatus.unauthorized, code, message);
}

/// Respons 404 NOT_FOUND untuk data yang tidak ditemukan.
Response notFound([
  String message = 'Data tidak ditemukan.',
  String code = 'NOT_FOUND',
]) {
  return errorResponse(HttpStatus.notFound, code, message);
}

/// Respons 409 CONFLICT untuk konflik data (misalnya data sudah terdaftar).
Response conflict([
  String message = 'Data sudah ada.',
  String code = 'CONFLICT',
]) {
  return errorResponse(HttpStatus.conflict, code, message);
}

/// Respons 422 UNPROCESSABLE_ENTITY untuk kegagalan validasi input.
Response validationError([
  String message = 'Validasi gagal.',
  String code = 'VALIDATION_ERROR',
]) {
  return errorResponse(HttpStatus.unprocessableEntity, code, message);
}

/// Respons 404 NOT_FOUND untuk data yang tidak ditemukan atau ID tidak valid.
Response notFoundResponse([String message = 'Data tidak ditemukan.']) {
  return errorResponse(HttpStatus.notFound, 'NOT_FOUND', message);
}

/// Respons 500 SERVER_ERROR tanpa membocorkan detail teknis ke client.
Response serverErrorResponse() {
  return errorResponse(
    HttpStatus.internalServerError,
    'SERVER_ERROR',
    'Terjadi kesalahan pada server.',
  );
}

/// Respons 503 SERVICE_UNAVAILABLE saat layanan katalog tidak tersedia.
Response serviceUnavailableResponse([
  String message = 'Layanan katalog sedang tidak tersedia.',
  String code = 'SERVICE_UNAVAILABLE',
]) {
  return errorResponse(HttpStatus.serviceUnavailable, code, message);
}

/// Respons 405 Method Not Allowed untuk HTTP method selain GET.
Response methodNotAllowedResponse() {
  return Response(statusCode: HttpStatus.methodNotAllowed);
}

/// Mengubah parameter path `id` menjadi angka positif, atau null jika tidak valid.
int? parsePositiveIntId(String raw) {
  final parsed = int.tryParse(raw);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

/// Mengubah timestamp dari MySQL ke format ISO 8601 dengan zona waktu (+07:00).
String formatIso8601WithOffset(String? rawTimestamp) {
  if (rawTimestamp == null || rawTimestamp.isEmpty) return '';

  // MySQL mengembalikan format 'YYYY-MM-DD HH:MM:SS' tanpa offset.
  final normalized = rawTimestamp.replaceFirst(' ', 'T');
  final dt = DateTime.tryParse(normalized);
  if (dt == null) return rawTimestamp;

  final offset = dt.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final totalMinutes = offset.inMinutes.abs();
  final hours = (totalMinutes ~/ 60).toString().padLeft(2, '0');
  final minutes = (totalMinutes % 60).toString().padLeft(2, '0');

  final year = dt.year.toString().padLeft(4, '0');
  final month = dt.month.toString().padLeft(2, '0');
  final day = dt.day.toString().padLeft(2, '0');
  final hour = dt.hour.toString().padLeft(2, '0');
  final minute = dt.minute.toString().padLeft(2, '0');
  final second = dt.second.toString().padLeft(2, '0');

  return '$year-$month-${day}T$hour:$minute:$second$sign$hours:$minutes';
}
