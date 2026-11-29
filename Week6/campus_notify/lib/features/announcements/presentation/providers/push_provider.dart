import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_errors.dart';
import '../../../../core/network/network_optimization_interceptors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../messaging/push_service.dart';
import 'dart:io' show Platform;

/// false bila google-services.json / GoogleService-Info.plist belum dipasang.
/// Login + secure storage tetap berjalan; fitur FCM dinonaktifkan.
/// Nilai sebenarnya di-override di main().
final firebaseReadyProvider = Provider<bool>((ref) => false);

/// Status inisialisasi FCM setelah login: izin + token + topik.
enum PushStatus { firebaseNotConfigured, permissionDenied, ready }

final pushSetupProvider = FutureProvider<PushStatus>((ref) async {
  if (!ref.watch(firebaseReadyProvider)) {
    return PushStatus.firebaseNotConfigured;
  }

  final granted = await requestNotificationPermission();
  if (!granted) return PushStatus.permissionDenied;

  final dio = ref.read(apiClientProvider);
  await initFcmToken(onToken: (token) async {
    // Token dikirim lewat body POST HTTPS, tidak pernah lewat query URL.
    await dio.post('/devices', data: {
      'fcm_token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
    });
  });
  return PushStatus.ready;
});

// ---------------------------------------------------------------------------
// Use case: cek konektivitas API (debug)
// Memindahkan logika dari widget ke provider agar build() bersih.
// ---------------------------------------------------------------------------

final checkApiProvider =
    AsyncNotifierProvider<CheckApiNotifier, String?>(CheckApiNotifier.new);

class CheckApiNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async => null;

  /// Lakukan GET /announcements untuk membuktikan interceptor token berjalan.
  Future<void> check() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final response = await ref.read(apiClientProvider).get(
        '/announcements',
        options: Options(
          extra: {
            GetResponseCacheInterceptor.cacheTtlExtraKey:
                const Duration(minutes: 2),
          },
        ),
      );
      return switch (
        response.extra[GetResponseCacheInterceptor.responseSourceExtraKey]
      ) {
        GetResponseSource.memoryCache => 'Berhasil (cache)',
        GetResponseSource.staleMemoryCache => 'Berhasil (cache offline)',
        _ => 'Berhasil',
      };
    });
  }
}

/// Pesan tampilan dari state checkApi — siap dipakai Text() tanpa logika di widget.
String checkApiMessage(AsyncValue<String?> state) => state.when(
      data: (v) => v ?? '',
      loading: () => 'Memanggil API...',
      error: (e, _) => friendlyErrorMessage(e),
    );
