import 'dart:convert';

import 'package:campus_notify/core/network/api_client.dart';
import 'package:campus_notify/core/network/network_optimization_interceptors.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions options, int call) respond;
  var calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    calls++;
    return respond(options, calls);
  }

  @override
  void close({bool force = false}) {}
}

Dio _buildClient({Future<String?> Function()? readAccess}) => buildApiClient(
  readAccess: readAccess ?? () async => null,
  readRefresh: () async => null,
  writeAccess: (_) async {},
  refreshToken: (_) async => throw StateError('Unexpected refresh'),
  baseUrl: 'https://test.local',
);

ResponseBody _jsonResponse(int call, {String? cacheControl}) =>
    ResponseBody.fromString(
      jsonEncode({'call': call}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (cacheControl != null) 'cache-control': [cacheControl],
      },
    );

void main() {
  test(
    'GET cache returns fresh response without another network request',
    () async {
      final dio = _buildClient();
      final adapter = _FakeAdapter((_, call) async => _jsonResponse(call));
      dio.httpClientAdapter = adapter;
      final options = Options(
        extra: {
          GetResponseCacheInterceptor.cacheTtlExtraKey: const Duration(
            minutes: 2,
          ),
        },
      );

      final first = await dio.get<Map<String, dynamic>>(
        '/announcements',
        options: options,
      );
      final second = await dio.get<Map<String, dynamic>>(
        '/announcements',
        options: options,
      );

      expect(
        first.extra[GetResponseCacheInterceptor.responseSourceExtraKey],
        GetResponseSource.network,
      );
      expect(
        second.extra[GetResponseCacheInterceptor.responseSourceExtraKey],
        GetResponseSource.memoryCache,
      );
      expect(second.data?['call'], 1);
      expect(adapter.calls, 1);
    },
  );

  test(
    'GET retries transient errors then serves stale cache when offline',
    () async {
      final dio = _buildClient();
      final adapter = _FakeAdapter((options, call) async {
        if (call > 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            message: 'offline',
          );
        }
        return _jsonResponse(call);
      });
      dio.httpClientAdapter = adapter;
      final options = Options(
        extra: {GetResponseCacheInterceptor.cacheTtlExtraKey: Duration.zero},
      );

      await dio.get<Map<String, dynamic>>('/announcements', options: options);
      final offline = await dio.get<Map<String, dynamic>>(
        '/announcements',
        options: options,
      );

      expect(
        offline.extra[GetResponseCacheInterceptor.responseSourceExtraKey],
        GetResponseSource.staleMemoryCache,
      );
      expect(offline.data?['call'], 1);
      expect(adapter.calls, 4);
    },
  );

  test('does not cache responses marked no-store', () async {
    final dio = _buildClient();
    final adapter = _FakeAdapter(
      (_, call) async => _jsonResponse(call, cacheControl: 'no-store'),
    );
    dio.httpClientAdapter = adapter;
    final options = Options(
      extra: {
        GetResponseCacheInterceptor.cacheTtlExtraKey: const Duration(
          minutes: 2,
        ),
      },
    );

    await dio.get('/announcements', options: options);
    final second = await dio.get<Map<String, dynamic>>(
      '/announcements',
      options: options,
    );

    expect(second.data?['call'], 2);
    expect(adapter.calls, 2);
  });

  test('keeps cached responses isolated by authorization token', () async {
    var accessToken = 'token-one';
    final dio = _buildClient(readAccess: () async => accessToken);
    final adapter = _FakeAdapter((_, call) async => _jsonResponse(call));
    dio.httpClientAdapter = adapter;
    final options = Options(
      extra: {
        GetResponseCacheInterceptor.cacheTtlExtraKey: const Duration(
          minutes: 2,
        ),
      },
    );

    await dio.get('/announcements', options: options);
    accessToken = 'token-two';
    final second = await dio.get<Map<String, dynamic>>(
      '/announcements',
      options: options,
    );

    expect(second.data?['call'], 2);
    expect(adapter.calls, 2);
  });

  test('POST is not retried on connection errors', () async {
    final dio = _buildClient();
    final adapter = _FakeAdapter((options, _) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'offline',
      );
    });
    dio.httpClientAdapter = adapter;

    await expectLater(dio.post('/devices'), throwsA(isA<DioException>()));

    expect(adapter.calls, 1);
  });
}
