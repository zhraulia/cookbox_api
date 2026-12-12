import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:cookbox_api/utils/report_helpers.dart';
import 'package:dart_frog/dart_frog.dart';

const Set<String> _validReportStatuses = {'diproses', 'dibalas', 'selesai'};

/// Kolom laporan yang dipetakan ke format kontrak API.
const String _reportSelectSql = '''
SELECT report_code, category, title, description, status,
       admin_reply, replied_at, created_at
FROM cookbox_app.reports
''';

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
  try {
    final userId = _authenticatedUserId(context);
    if (userId == null) {
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(await context.request.body());
    } on FormatException {
      return badRequest('Body permintaan harus berupa JSON yang valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      return badRequest('Body permintaan harus berupa objek JSON.');
    }

    final validation = validateCreateReportBody(decoded);
    if (!validation.isValid) {
      return validationError(validation.errorMessage!);
    }
    final input = validation.data!;
    final db = context.read<Database>();

    int? reportId;
    const maxAttempts = 5;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final reportCode = _generateReportCode();
      try {
        final result = await db.execute(
          'INSERT INTO cookbox_app.reports '
          '(report_code, user_id, category, title, description, status) '
          'VALUES (:reportCode, :userId, :category, :title, :description, :status)',
          {
            'reportCode': reportCode,
            'userId': userId,
            'category': input.category,
            'title': input.title,
            'description': input.description,
            'status': 'diproses',
          },
        );
        reportId = result.lastInsertID.toInt();
        break;
      } catch (e) {
        final message = e.toString();
        final duplicate =
            message.contains('1062') || message.contains('Duplicate entry');
        if (!duplicate || attempt == maxAttempts - 1) rethrow;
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
    return serverErrorResponse();
  }
}

int? _authenticatedUserId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}

String _generateReportCode() {
  final number = 1000 + Random.secure().nextInt(9000);
  return '#LP-$number';
}
