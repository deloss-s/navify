/// Where the server is and who signs in to it.
class ServerConfig {
  const ServerConfig({
    required this.url,
    required this.username,
    required this.password,
  });

  final Uri url;
  final String username;
  final String password;

  /// Leaves out the password.
  @override
  String toString() => 'ServerConfig($username)';
}

/// Turns what the user typed into a base URL, or returns null when it cannot
/// be one. Without a scheme only `https` is assumed.
Uri? normalizeServerUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty || uri.host.contains(' ')) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  final path = uri.pathSegments.where((segment) => segment.isNotEmpty);
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    pathSegments: path.isEmpty ? null : path,
  );
}
