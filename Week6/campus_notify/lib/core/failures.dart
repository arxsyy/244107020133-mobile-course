/// Hierarki kegagalan domain — dipakai use case & presentation, bebas dari Dio/Exception mentah.
/// Presentation cukup pola match terhadap tipe ini tanpa tahu detail jaringan.
sealed class Failure {
  const Failure(this.message);
  final String message;
}

/// Gagal terhubung / time-out ke server.
class NetworkFailure extends Failure {
  const NetworkFailure(super.message);
}

/// Respons HTTP 4xx yang bukan 401 (mis. 403, 404).
class ServerFailure extends Failure {
  const ServerFailure(super.message);
}

/// Kredensial salah atau sesi habis (401 / data login invalid).
class AuthFailure extends Failure {
  const AuthFailure(super.message);
}

/// Kesalahan lain yang tidak dipetakan.
class UnknownFailure extends Failure {
  const UnknownFailure(super.message);
}

