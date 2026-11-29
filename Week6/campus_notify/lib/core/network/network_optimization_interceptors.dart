import 'dart:convert';

import 'package:dio/dio.dart';

enum GetResponseSource { network, memoryCache, staleMemoryCache }

class GetResponseCacheInterceptor extends Interceptor {
  static const cacheTtlExtraKey = 'getResponseCacheTtl';
  static const responseSourceExtraKey = 'getResponseSource';
  static const _maxEntries = 50;
  static const _maxBytes = 5 * 1024 * 1024;

  final Map<(String, String?), _CacheEntry> _entries = {};
  var _cacheBytes = 0;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final ttl = _cacheTtl(options);
    if (options.method != 'GET' || ttl == null) {
      handler.next(options);
      return;
    }

    final key = _cacheKey(options);
    final entry = _entries[key];
    if (entry == null) {
      handler.next(options);
      return;
    }

    _entries
      ..remove(key)
      ..[key] = entry;
    if (DateTime.now().difference(entry.cachedAt) < ttl) {
      handler.resolve(_response(options, entry, GetResponseSource.memoryCache));
      return;
    }

    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final options = response.requestOptions;
    final ttl = _cacheTtl(options);
    if (options.method == 'GET' && ttl != null) {
      final key = _cacheKey(options);
      if (_hasNoStoreDirective(response.headers)) {
        _remove(key);
      } else if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300) {
        try {
          final encodedData = jsonEncode(response.data);
          _remember(
            key,
            _CacheEntry(
              encodedData: encodedData,
              sizeInBytes: utf8.encode(encodedData).length,
              statusCode: response.statusCode!,
              statusMessage: response.statusMessage,
              headers: response.headers,
              cachedAt: DateTime.now(),
            ),
          );
          response.extra[responseSourceExtraKey] = GetResponseSource.network;
        } on JsonUnsupportedObjectError {
          // Non-JSON responses remain usable but are not stored in this cache.
        }
      }
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    if (options.method == 'GET' &&
        _cacheTtl(options) != null &&
        _isConnectionFailure(err)) {
      final entry = _entries[_cacheKey(options)];
      if (entry != null) {
        handler.resolve(
          _response(options, entry, GetResponseSource.staleMemoryCache),
        );
        return;
      }
    }
    handler.next(err);
  }

  Duration? _cacheTtl(RequestOptions options) {
    final value = options.extra[cacheTtlExtraKey];
    if (value is Duration && !value.isNegative) return value;
    return null;
  }

  (String, String?) _cacheKey(RequestOptions options) =>
      (options.uri.toString(), options.headers['Authorization']?.toString());

  Response<dynamic> _response(
    RequestOptions options,
    _CacheEntry entry,
    GetResponseSource source,
  ) {
    return Response<dynamic>(
      requestOptions: options,
      data: jsonDecode(entry.encodedData),
      statusCode: entry.statusCode,
      statusMessage: entry.statusMessage,
      headers: entry.headers,
      extra: {...options.extra, responseSourceExtraKey: source},
    );
  }

  void _remember((String, String?) key, _CacheEntry entry) {
    if (entry.sizeInBytes > _maxBytes) return;

    _remove(key);
    _entries[key] = entry;
    _cacheBytes += entry.sizeInBytes;
    while (_entries.length > _maxEntries || _cacheBytes > _maxBytes) {
      _remove(_entries.keys.first);
    }
  }

  void _remove((String, String?) key) {
    final entry = _entries.remove(key);
    if (entry != null) _cacheBytes -= entry.sizeInBytes;
  }

  bool _hasNoStoreDirective(Headers headers) {
    final directives = headers.value('cache-control');
    return directives?.toLowerCase().contains('no-store') ?? false;
  }

  bool _isConnectionFailure(DioException error) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }
}

class GetRetryInterceptor extends Interceptor {
  GetRetryInterceptor(this._dio);

  static const _retryCountExtraKey = 'getRetryCount';
  static const _maxRetries = 2;
  static const _initialDelay = Duration(milliseconds: 250);

  final Dio _dio;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final retryCount = options.extra[_retryCountExtraKey] as int? ?? 0;
    if (options.method != 'GET' ||
        !_isConnectionFailure(err) ||
        retryCount >= _maxRetries) {
      handler.next(err);
      return;
    }

    await Future<void>.delayed(_initialDelay * (1 << retryCount));
    options.extra[_retryCountExtraKey] = retryCount + 1;
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  bool _isConnectionFailure(DioException error) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }
}

class _CacheEntry {
  const _CacheEntry({
    required this.encodedData,
    required this.sizeInBytes,
    required this.statusCode,
    required this.statusMessage,
    required this.headers,
    required this.cachedAt,
  });

  final String encodedData;
  final int sizeInBytes;
  final int statusCode;
  final String? statusMessage;
  final Headers headers;
  final DateTime cachedAt;
}
