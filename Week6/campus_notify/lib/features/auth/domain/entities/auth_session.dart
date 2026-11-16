/// Entitas domain: data sesi otentikasi pengguna.
/// Bebas dari library eksternal — murni data Dart.
class AuthSession {
  const AuthSession({required this.access, required this.refresh});

  final String access;
  final String refresh;
}

