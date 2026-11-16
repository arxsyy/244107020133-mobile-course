import '../entities/auth_session.dart';

/// Kontrak (interface) repository autentikasi.
/// Domain mendefinisikan APA yang dibutuhkan; Data yang mengimplementasikan BAGAIMANA.
/// Bergantung pada entitas domain, tidak pada Dio/HTTP/Firebase.
abstract interface class IAuthRepository {
  /// Login dengan email dan password → mengembalikan sesi baru.
  /// Melempar [Exception] bila kredensial tidak valid.
  Future<AuthSession> login({
    required String email,
    required String password,
  });

  /// Minta access token baru menggunakan refresh token yang masih valid.
  /// Melempar [Exception] bila refresh token sudah kedaluwarsa.
  Future<String> refresh(String refreshToken);
}

