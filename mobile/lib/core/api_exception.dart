class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.details = const {},
  });

  /// 0 means the server could not be reached.
  final int statusCode;
  final String code;
  final String message;
  final Map<String, dynamic> details;

  bool get isNetworkError => statusCode == 0;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
