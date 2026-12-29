import 'dart:io';
import 'dart:typed_data';

/// A local HTTP(S) server that serves [files] with range support, slowly
/// enough to expose a gap between tracks that are not loaded in advance.
class AudioServer {
  AudioServer._(this._server, this._scheme, this._files);

  static Future<AudioServer> start(
    Map<String, Uint8List> files, {
    String? certificate,
  }) async {
    const dir = 'test/support/tls';
    final server = certificate == null
        ? await HttpServer.bind('localhost', 0)
        : await HttpServer.bindSecure(
            'localhost',
            0,
            SecurityContext()
              ..useCertificateChain('$dir/$certificate.pem')
              ..usePrivateKey('$dir/$certificate.key.pem'),
          );
    final result = AudioServer._(
      server,
      certificate == null ? 'http' : 'https',
      files,
    );
    server.listen(result._handle, onError: (Object _) {});
    return result;
  }

  final HttpServer _server;
  final String _scheme;
  final Map<String, Uint8List> _files;

  /// The User-Agent of every request that got through.
  final userAgents = <String?>[];

  Uri url(String file) => Uri.parse(
    '$_scheme://localhost:${_server.port}/$file?u=user&t=secret-token&s=salt',
  );

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    userAgents.add(request.headers.value('user-agent'));
    final data = _files[request.uri.pathSegments.last]!;
    final range = RegExp(r'bytes=(\d+)-')
        .firstMatch(request.headers.value('range') ?? '');
    final start = int.parse(range?[1] ?? '0');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final response = request.response;
    if (range != null) {
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          'content-range',
          'bytes $start-${data.length - 1}/${data.length}',
        );
    }
    response
      ..headers.contentType = ContentType('audio', 'flac')
      ..headers.set('accept-ranges', 'bytes')
      ..contentLength = data.length - start
      ..add(Uint8List.sublistView(data, start));
    try {
      await response.close();
    } on IOException {
      // The player dropped the connection, as it does on a seek.
    }
  }
}
