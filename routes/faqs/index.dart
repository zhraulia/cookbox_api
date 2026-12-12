import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// Menangani `GET /faqs` tanpa autentikasi.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) {
    return methodNotAllowedResponse();
  }

  try {
    final category = context.request.uri.queryParameters['category'];
    final query = context.request.uri.queryParameters['q']?.trim() ?? '';
    final conditions = <String>[];
    final params = <String, dynamic>{};

    if (category != null && category.isNotEmpty) {
      conditions.add('BINARY category = BINARY :category');
      params['category'] = category;
    }
    if (query.isNotEmpty) {
      conditions.add('(question LIKE :questionQuery OR answer LIKE :answerQuery)');
      params['questionQuery'] = '%$query%';
      params['answerQuery'] = '%$query%';
    }

    final whereClause =
        conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')} ';
    final result = await context.read<Database>().execute(
      'SELECT id, category, question, answer, icon_name, color_hex '
      'FROM cookbox_app.faqs '
      '$whereClause'
      'ORDER BY sort_order ASC, id ASC',
      params,
    );

    final faqs = result.rows.map((row) {
      final values = row.assoc();
      return <String, dynamic>{
        'id': values['id'] ?? '',
        'category': values['category'] ?? '',
        'question': values['question'] ?? '',
        'answer': values['answer'] ?? '',
        'iconName': values['icon_name'],
        'colorHex': values['color_hex'],
      };
    }).toList();

    return Response.json(body: faqs);
  } catch (e, st) {
    // ignore: avoid_print
    print('[GET /faqs] Error: $e');
    // ignore: avoid_print
    print(st);
    return serverErrorResponse();
  }
}
