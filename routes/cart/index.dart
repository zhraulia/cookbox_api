import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/middleware/auth_middleware.dart';
import 'package:cookbox_api/platform/platform_client.dart';
import 'package:cookbox_api/utils/api_response.dart';
import 'package:dart_frog/dart_frog.dart';

/// GET /cart dan DELETE /cart.
Future<Response> onRequest(RequestContext context) async {
  switch (context.request.method) {
    case HttpMethod.get:
      return _getCart(context);
    case HttpMethod.delete:
      return _clearCart(context);
    default:
      return methodNotAllowedResponse();
  }
}

Future<Response> _getCart(RequestContext context) async {
  try {
    final userId = _userId(context);
    if (userId == null)
      return unauthorized('Token tidak valid atau kedaluwarsa.');

    final db = context.read<Database>();
    final result = await db.execute(
      'SELECT menu_id, quantity '
      'FROM cookbox_app.cart_items '
      'WHERE user_id = :userId '
      'ORDER BY updated_at DESC, id DESC',
      {'userId': userId},
    );
    if (result.rows.isEmpty)
      return Response.json(body: <Map<String, dynamic>>[]);

    final platformClient = PlatformClient();
    final items = <Map<String, dynamic>>[];
    for (final row in result.rows) {
      final menuId = int.tryParse(row.colByName('menu_id') ?? '');
      final quantity = int.tryParse(row.colByName('quantity') ?? '');
      if (menuId == null || quantity == null || quantity <= 0) continue;

      final menu = await platformClient.getMenu(menuId);
      if (menu == null) continue;
      items.add({...menu, 'menuId': menuId.toString(), 'quantity': quantity});
    }
    return Response.json(body: items);
  } on PlatformUnavailableException {
    return serviceUnavailableResponse();
  } catch (e, st) {
    print('[GET /cart] Error: $e');
    print(st);
    return serverErrorResponse();
  }
}

Future<Response> _clearCart(RequestContext context) async {
  try {
    final userId = _userId(context);
    if (userId == null)
      return unauthorized('Token tidak valid atau kedaluwarsa.');
    await context.read<Database>().execute(
      'DELETE FROM cookbox_app.cart_items WHERE user_id = :userId',
      {'userId': userId},
    );
    return Response(statusCode: HttpStatus.noContent);
  } catch (e, st) {
    print('[DELETE /cart] Error: $e');
    print(st);
    return serverErrorResponse();
  }
}

int? _userId(RequestContext context) {
  final authUser = context.read<AuthUser>();
  return int.tryParse(authUser.userId);
}
