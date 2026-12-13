import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/report_helpers.dart';
import 'package:cookbox_api/utils/review_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

const Set<String> _validReportStatuses = {'diproses', 'dibalas', 'selesai'};

/// Kolom laporan yang dipetakan ke format kontrak API.
const String _reportSelectSql = '''
SELECT report_code, category, title, description, status,
       admin_reply, replied_at, created_at, photo_url
FROM cookbox_app.reports
''';

class _ParsedReportRequest {
  const _ParsedReportRequest({
    required this.input,
    this.photo,
  });

  final ValidatedReportInput input;
  final ValidatedReviewPhoto? photo;
}

class _ParseReportOutcome {
  const _ParseReportOutcome.success(this.data) : errorResponse = null;
  const _ParseReportOutcome.failure(this.errorResponse) : data = null;

  final _ParsedReportRequest? data;
  final Response? errorResponse;
}

/// Menangani `GET /reports` dan `POST /reports`.
Future<Response> onRequest(RequestContext context) async {
  switch (context.request.method) {
    case HttpMethod.get:
      return _handleGetReports(context);
    case HttpMethod.post:
      return _handleCreateReport(context);
    default:
      return methodNotAllowedResponse();
  }
}

/// Membaca body JSON biasa atau multipart dengan lampiran foto opsional.
Future<_ParseReportOutcome> _parseReportRequest(Request request) async {
  final contentType = (request.headers['content-type'] ??
          request.headers['Content-Type'] ??
          '')
      .toLowerCase();

  if (contentType.startsWith('multipart/form-data')) {
    final FormData formData;
    try {
      formData = await request.formData();
    } on Object {
      return _ParseReportOutcome.failure(
        badRequest('Body multipart/form-data tidak dapat dibaca.'),
      );
    }

    final validation = validateCreateReportBody(formData.fields);
    if (!validation.isValid) {
      return _ParseReportOutcome.failure(
        validationError(validation.errorMessage!),
      );
    }

    ValidatedReviewPhoto? validatedPhoto;
    final uploadedPhoto = formData.files['photo'];
    if (uploadedPhoto != null) {
      final bytes = await readUploadedFileWithLimit(uploadedPhoto);
      if (bytes == null) {
        return _ParseReportOutcome.failure(
          validationError('Ukuran foto bukti maksimal 5 MB.'),
        );
      }

      final hasFileName = uploadedPhoto.name.trim().isNotEmpty;
      if (bytes.isNotEmpty || hasFileName) {
        final photoValidation = validateReviewPhotoBytes(bytes);
        if (!photoValidation.isValid) {
          final message = photoValidation.errorMessage!.replaceAll(
            'foto ulasan',
            'foto bukti',
          );
          return _ParseReportOutcome.failure(validationError(message));
        }
        validatedPhoto = photoValidation.data;
      }
    }

    return _ParseReportOutcome.success(
      _ParsedReportRequest(
        input: validation.data!,
        photo: validatedPhoto,
      ),
    );
  }

  final dynamic decoded;
  try {
    decoded = jsonDecode(await request.body());
  } on Object {
    return _ParseReportOutcome.failure(
      badRequest('Body permintaan harus berupa JSON yang valid.'),
    );
  }
  if (decoded is! Map<String, dynamic>) {
    return _ParseReportOutcome.failure(
      badRequest('Body permintaan harus berupa objek JSON.'),
    );
  }

  final validation = validateCreateReportBody(decoded);
  if (!validation.isValid) {
    return _ParseReportOutcome.failure(
      validationError(validation.errorMessage!),
    );
  }

  return _ParseReportOutcome.success(
    _ParsedReportRequest(input: validation.data!),
  );
}

/// Mengambil laporan milik pengguna login, terbaru lebih dahulu.
Future<Response> _handleGetReports(RequestContext context) async {
  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final status = context.request.uri.queryParameters['status']?.trim() ?? '';
    if (status.isNotEmpty && !_validReportStatuses.contains(status)) {
      return validationError(
        'Status laporan harus diproses, dibalas, atau selesai.',
      );
    }

    final params = <String, dynamic>{'userId': userId};
    var whereClause = 'WHERE user_id = :userId ';
    if (status.isNotEmpty) {
      whereClause += 'AND status = :status ';
      params['status'] = status;
    }

    final result = await context.read<Database>().execute(
      '$_reportSelectSql'
      '$whereClause'
      'ORDER BY created_at DESC, id DESC',
      params,
    );
    final reports = result.rows
        .map((row) => reportMapToJson(row.assoc()))
        .toList();
    return Response.json(body: reports);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /reports] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}

/// Membuat laporan baru dengan status awal `diproses`.
Future<Response> _handleCreateReport(RequestContext context) async {
  String? savedPhotoUrl;
  var reportInserted = false;
  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    final parsed = await _parseReportRequest(context.request);
    if (parsed.errorResponse != null) {
      return parsed.errorResponse!;
    }
    final payload = parsed.data!;
    final db = context.read<Database>();

    int? reportId;
    const maxAttempts = 5;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final reportCode = _generateReportCode();
      if (payload.photo != null) {
        final reportNumber = int.parse(reportCode.substring(4));
        savedPhotoUrl = await _saveReportPhoto(
          reportNumber: reportNumber,
          photo: payload.photo!,
        );
      }

      try {
        final result = await db.execute(
          'INSERT INTO cookbox_app.reports '
          '(report_code, user_id, category, title, description, status, photo_url) '
          'VALUES (:reportCode, :userId, :category, :title, :description, :status, :photoUrl)',
          {
            'reportCode': reportCode,
            'userId': userId,
            'category': payload.input.category,
            'title': payload.input.title,
            'description': payload.input.description,
            'status': 'diproses',
            'photoUrl': savedPhotoUrl,
          },
        );
        reportId = result.lastInsertID.toInt();
        reportInserted = true;
        break;
      } catch (e) {
        final message = e.toString();
        final duplicate =
            message.contains('1062') || message.contains('Duplicate entry');
        if (!duplicate || attempt == maxAttempts - 1) rethrow;
        await deleteLocalReviewPhoto(savedPhotoUrl);
        savedPhotoUrl = null;
      }
    }

    if (reportId == null) return serverErrorResponse();

    final result = await db.execute(
      '$_reportSelectSql'
      'WHERE id = :id AND user_id = :userId '
      'LIMIT 1',
      {'id': reportId, 'userId': userId},
    );
    if (result.rows.isEmpty) return serverErrorResponse();

    return Response.json(
      statusCode: HttpStatus.created,
      body: reportMapToJson(result.rows.first.assoc()),
    );
  } catch (e, st) {
    // ignore: avoid_print
    print('[POST /reports] Error: $e');
    // ignore: avoid_print
    print(st);
    if (!reportInserted) {
      await deleteLocalReviewPhoto(savedPhotoUrl);
    }
    return serverErrorResponse();
  }
}

/// Menyimpan foto laporan di folder unggahan bersama dengan nama file acak.
Future<String> _saveReportPhoto({
  required int reportNumber,
  required ValidatedReviewPhoto photo,
}) async {
  final dir = Directory(kReviewUploadsDirPath);
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }

  final randomHex = List<String>.generate(
    8,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  final fileName =
      'report_${reportNumber}_${timestamp}_$randomHex.${photo.extension}';
  final file = File('${dir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(photo.bytes, flush: true);

  return '$kReviewUploadsUrlPrefix$fileName';
}

int? _authenticatedUserId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}

String _generateReportCode() {
  final number = 1000 + Random.secure().nextInt(9000);
  return '#LP-$number';
}
