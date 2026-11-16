import 'package:campus_notify/core/network/api_client.dart';
import 'package:campus_notify/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:campus_notify/features/auth/data/sources/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_push_test.dart' show FakeTokenStore;

class _FailingRefreshRepo extends AuthRepositoryImpl {
  @override
  Future<String> refresh(String refreshToken) async =>
      throw Exception('refresh kedaluwarsa');
}

/// Adapter palsu: 401 untuk token lama, 200 untuk token hasil refresh.
class _FakeAdapter implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? _,
      Future<void>? _) async {
    calls++;
    final auth = options.headers['Authorization'] as String?;
    final ok = auth != null && auth.contains('renewed');
    return ResponseBody.fromString(ok ? '{"ok":true}' : '{}', ok ? 200 : 401,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
  }

  @override
  void close({bool force = false}) {}
}

/// Helper: bangun Dio dari FakeTokenStore dan AuthRepositoryImpl.
Dio _buildDio(FakeTokenStore store, AuthRepositoryImpl repo,
    {void Function()? onSessionExpired}) {
  return buildApiClient(
    readAccess: store.readAccess,
    readRefresh: store.readRefresh,
    writeAccess: (newAccess) => store.save(
      access: newAccess,
      refresh: store.refresh ?? '',
    ),
    refreshToken: repo.refresh,
    onSessionExpired: onSessionExpired,
  );
}

void main() {
  test('401 memicu refresh sekali lalu request diulang', () async {
    final store = FakeTokenStore()
      ..access = 'old'
      ..refresh = 'mock-refresh';
    final dio = _buildDio(store, AuthRepositoryImpl());
    final adapter = _FakeAdapter();
    dio.httpClientAdapter = adapter;

    final res = await dio.get('/announcements');
    expect(res.statusCode, 200);
    expect(adapter.calls, 2); // request awal + 1 retry
    expect(store.access, startsWith('mock-access-renewed-'));
  });

  test('refresh gagal -> token dibersihkan dan sesi berakhir', () async {
    final store = FakeTokenStore()
      ..access = 'old'
      ..refresh = 'mock-refresh';
    var expired = false;
    final dio = _buildDio(store, _FailingRefreshRepo(),
        onSessionExpired: () => expired = true);
    dio.httpClientAdapter = _FakeAdapter();

    await expectLater(dio.get('/announcements'), throwsA(isA<DioException>()));
    expect(store.access, isNull);
    expect(store.refresh, isNull);
    expect(expired, isTrue);
  });
}
