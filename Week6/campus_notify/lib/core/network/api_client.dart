import 'package:dio/dio.dart';

import 'network_optimization_interceptors.dart';

/// Callback untuk membaca access token saat ini dari penyimpanan aman.
typedef AccessTokenReader = Future<String?> Function();

/// Callback untuk membaca refresh token dari penyimpanan aman.
typedef RefreshTokenReader = Future<String?> Function();

/// Callback untuk menyimpan access token baru setelah rotasi.
typedef AccessTokenWriter = Future<void> Function(String newAccess);

/// Callback yang dipanggil saat refresh gagal → router harus kembali ke /login.
typedef SessionExpiredCallback = void Function();

/// Callback ke AuthRepository.refresh() tanpa import langsung ke feature auth.
typedef TokenRefresher = Future<String> Function(String refreshToken);

/// Dio yang sudah dilengkapi:
/// - interceptor penambah header Authorization dari penyimpanan aman,
/// - interceptor retry 401: refresh sekali → ulangi request,
/// - interceptor sesi habis: bersihkan token dan panggil [onSessionExpired].
///
/// Semua dependensi dilewatkan via parameter agar [core/network] tidak
/// mengimpor langsung dari [features/auth] (dependency inversion).
Dio buildApiClient({
  required AccessTokenReader readAccess,
  required RefreshTokenReader readRefresh,
  required AccessTokenWriter writeAccess,
  required TokenRefresher refreshToken,
  SessionExpiredCallback? onSessionExpired,
  String baseUrl = 'https://example-campus-api.test',
}) {
  final dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));

  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) async {
      final access = await readAccess();
      if (access != null) {
        options.headers['Authorization'] = 'Bearer $access';
      }
      handler.next(options);
    },
    onError: (e, handler) async {
      final alreadyRetried = e.requestOptions.extra['retried'] == true;
      if (e.response?.statusCode == 401 && !alreadyRetried) {
        final refresh = await readRefresh();
        if (refresh == null) return handler.next(e);
        try {
          final renewed = await refreshToken(refresh);
          await writeAccess(renewed);
          final retry = await dio.fetch(
            e.requestOptions
              ..headers['Authorization'] = 'Bearer $renewed'
              ..extra['retried'] = true,
          );
          return handler.resolve(retry);
        } catch (_) {
          await writeAccess(''); // sinyal "token kosong"
          onSessionExpired?.call();
        }
      }
      handler.next(e);
    },
  ));
  dio.interceptors
    ..add(GetRetryInterceptor(dio))
    ..add(GetResponseCacheInterceptor());

  return dio;
}
