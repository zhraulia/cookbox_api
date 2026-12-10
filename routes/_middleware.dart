import 'dart:io';

import 'package:cookbox_api/db/database.dart';
import 'package:dart_frog/dart_frog.dart';

/// Middleware global untuk CORS dan menyediakan koneksi database ke seluruh route.
Handler middleware(Handler handler) {
  return handler
      .use(_corsMiddleware())
      .use(provider<Database>((_) => Database.instance));
}

Middleware _corsMiddleware() {
  const corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept, Authorization',
  };

  return (handler) {
    return (context) async {
      if (context.request.method == HttpMethod.options) {
        return Response(
          statusCode: HttpStatus.noContent,
          headers: corsHeaders,
        );
      }
      final response = await handler(context);
      return response.copyWith(
        headers: {
          ...response.headers,
          ...corsHeaders,
        },
      );
    };
  };
}
