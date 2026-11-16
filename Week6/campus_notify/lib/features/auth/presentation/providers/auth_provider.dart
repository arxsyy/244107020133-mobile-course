import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../../data/sources/token_store.dart';
import '../../domain/repositories/i_auth_repository.dart';
import '../../domain/usecases/login_usecase.dart';

// ---------------------------------------------------------------------------
// Providers infrastruktur (data layer)
// ---------------------------------------------------------------------------

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore());

/// Provider interface: presentation & core tidak perlu tahu tentang Impl.
final authRepositoryProvider = Provider<IAuthRepository>(
  (ref) => AuthRepositoryImpl(),
);

final loginUseCaseProvider = Provider<LoginUseCase>(
  (ref) => LoginUseCase(ref.watch(authRepositoryProvider)),
);

/// Dio yang sudah dilengkapi interceptor token + refresh 401 idempoten.
/// Dipakai oleh fitur apapun yang perlu HTTP (announcements, push, dsb.).
final apiClientProvider = Provider<Dio>((ref) {
  final store = ref.watch(tokenStoreProvider);
  final repo = ref.watch(authRepositoryProvider);
  return buildApiClient(
    readAccess: store.readAccess,
    readRefresh: store.readRefresh,
    writeAccess: (newAccess) =>
        store.save(access: newAccess, refresh: ''), // token baru, refresh lama dipertahankan
    refreshToken: repo.refresh,
    onSessionExpired: () => ref.invalidate(authStateProvider),
  );
});

// ---------------------------------------------------------------------------
// State auth
// ---------------------------------------------------------------------------

final authStateProvider =
    AsyncNotifierProvider<AuthNotifier, bool>(AuthNotifier.new);

class AuthNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final token = await ref.watch(tokenStoreProvider).readAccess();
    return token != null && token.isNotEmpty;
  }

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final useCase = ref.read(loginUseCaseProvider);
      final session = await useCase(email: email, password: password);
      await ref
          .read(tokenStoreProvider)
          .save(access: session.access, refresh: session.refresh);
      return true;
    });
  }

  Future<void> logout() async {
    await ref.read(tokenStoreProvider).clear();
    ref.invalidateSelf();
  }
}

