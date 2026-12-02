import 'dart:io';

import 'package:flutter/services.dart';

/// Servidor HTTP en 127.0.0.1 que sirve los assets del aula (HTML, JS, GLB).
/// Los módulos ES e import maps no funcionan bien desde file://, y así el mismo HTML
/// corre igual en Android, iOS, macOS y Windows.
class AssetServer {
  AssetServer._(this._server);
  final HttpServer _server;

  static AssetServer? _instance;

  static Future<AssetServer> start() async {
    if (_instance != null) return _instance!;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = AssetServer._(server);
    server.listen(s._handle);
    return _instance = s;
  }

  Uri url(String assetPath) => Uri.parse('http://127.0.0.1:${_server.port}/$assetPath');

  static const _types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'css': 'text/css; charset=utf-8',
    'json': 'application/json; charset=utf-8',
    'glb': 'model/gltf-binary',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'svg': 'image/svg+xml',
  };

  Future<void> _handle(HttpRequest req) async {
    final path = Uri.decodeComponent(req.uri.path).replaceFirst(RegExp(r'^/+'), '');
    final res = req.response;
    if (!path.startsWith('assets/') || path.contains('..')) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return;
    }
    try {
      final data = await rootBundle.load(path);
      res.headers.contentType = ContentType.parse(_types[path.split('.').last] ?? 'application/octet-stream');
      res.headers.set('Cache-Control', 'no-cache');
      res.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {
      res.statusCode = HttpStatus.notFound;
    }
    await res.close();
  }
}
