/// Resolves the backend API base URL from the active build flavor and an optional
/// `API_BASE_URL` compile-time override.
String resolveApiBaseUrl({required String? flavor, String? apiBaseUrlOverride}) {
  final override = apiBaseUrlOverride?.trim() ?? '';
  if (override.isNotEmpty) return override;
  return switch (flavor) {
    'prod' => 'https://cesta.tsantana.dev',
    'dev' || null || '' => 'https://cesta-dev.tsantana.dev',
    final unknown => throw ArgumentError.value(unknown, 'flavor', 'Unknown app flavor'),
  };
}
