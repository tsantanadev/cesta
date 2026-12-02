import 'package:cesta/src/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dev flavor defaults to dev backend URL', () {
    expect(resolveApiBaseUrl(flavor: 'dev'), 'https://cesta-dev.tsantana.dev');
  });

  test('prod flavor defaults to prod backend URL', () {
    expect(resolveApiBaseUrl(flavor: 'prod'), 'https://cesta.tsantana.dev');
  });

  test('explicit API_BASE_URL override takes precedence over dev and prod flavors', () {
    expect(resolveApiBaseUrl(flavor: 'dev', apiBaseUrlOverride: 'http://10.0.2.2:8080'), 'http://10.0.2.2:8080');
    expect(resolveApiBaseUrl(flavor: 'prod', apiBaseUrlOverride: '  http://mac.local:8080  '), 'http://mac.local:8080');
    expect(resolveApiBaseUrl(flavor: 'prod', apiBaseUrlOverride: '   '), 'https://cesta.tsantana.dev');
  });

  test('null or empty flavor defaults to dev backend URL', () {
    expect(resolveApiBaseUrl(flavor: null), 'https://cesta-dev.tsantana.dev');
    expect(resolveApiBaseUrl(flavor: ''), 'https://cesta-dev.tsantana.dev');
  });

  test('unknown non-empty flavor throws ArgumentError', () {
    expect(() => resolveApiBaseUrl(flavor: 'staging'), throwsArgumentError);
  });
}
