enum ApiErrorKind {
  unreachable,
  certificate,

  /// The server answers `https://` without encryption.
  noHttps,
  badCredentials,
  notNavidrome,
  forbidden,
  notFound,
  server,

  /// The server lacks a function that newer versions have.
  unsupported,

  /// More songs than fit into one request.
  tooLong,

  /// The app dropped the request itself.
  cancelled,
}

/// A failed request. Never carries the URL, which holds the user's token.
class ApiError implements Exception {
  const ApiError(this.kind, [this.detail]);

  final ApiErrorKind kind;

  /// The server's own words, when it gave any.
  final String? detail;

  /// Whether trying the same request again may help.
  bool get isNetwork =>
      kind == ApiErrorKind.unreachable ||
      kind == ApiErrorKind.certificate ||
      kind == ApiErrorKind.noHttps;

  String get message => switch (kind) {
    ApiErrorKind.unreachable =>
      'Cannot reach the server. Check the address and your connection.',
    ApiErrorKind.certificate =>
      "The server's certificate is not valid, so the connection is not safe.",
    ApiErrorKind.noHttps =>
      'This server does not use HTTPS. If that is right, start the address '
          'with http://',
    ApiErrorKind.badCredentials => 'Wrong username or password.',
    ApiErrorKind.notNavidrome =>
      'There is no Navidrome server at this address.',
    ApiErrorKind.forbidden => 'You do not have permission to do this.',
    ApiErrorKind.notFound => 'This is no longer on the server.',
    ApiErrorKind.unsupported =>
      'This version of Navidrome cannot do that. Update the server.',
    ApiErrorKind.tooLong =>
      'Playlists with more than 5,000 songs cannot be reordered.',
    ApiErrorKind.cancelled => 'Cancelled.',
    ApiErrorKind.server =>
      detail == null
          ? 'The server ran into an error.'
          : 'The server ran into an error: $detail',
  };

  @override
  String toString() => message;
}
