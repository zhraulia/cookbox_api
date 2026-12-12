import 'dart:io';

import 'package:cookbox_api/timers/background_scheduler.dart';
import 'package:dart_frog/dart_frog.dart';

/// Dijalankan sekali saat server Dart Frog mulai berjalan (tidak diulang
/// setiap hot reload) untuk menyalakan kerangka timer latar belakang bersama.
Future<void> init(InternetAddress ip, int port) async {
  BackgroundScheduler.instance.start();
}

/// Titik masuk server HTTP Dart Frog.
///
/// Memastikan scheduler sudah aktif dan menambahkan header CORS untuk
/// file statis di folder `public/` (misalnya foto ulasan pada Flutter Web).
Future<HttpServer> run(Handler handler, InternetAddress ip, int port) {
  BackgroundScheduler.instance.start();
  return serve(_ensureCorsHeaders(handler), ip, port);
}

Handler _ensureCorsHeaders(Handler handler) {
  return (RequestContext context) async {
    final response = await handler(context);
    final hasOriginHeader = response.headers.keys.any(
      (key) => key.toLowerCase() == 'access-control-allow-origin',
    );
    if (hasOriginHeader) {
      return response;
    }

    return response.copyWith(
      headers: {
        ...response.headers,
        'Access-Control-Allow-Origin': '*',
      },
    );
  };
}
