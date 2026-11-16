import '../entities/auth_session.dart';
import '../repositories/i_auth_repository.dart';

/// Use case: Login pengguna.
/// Satu-satunya titik yang presentation boleh panggil untuk proses login.
/// Presentation tidak perlu tahu apakah datanya dari mock, Firebase, atau REST.
class LoginUseCase {
  const LoginUseCase(this._repository);

  final IAuthRepository _repository;

  Future<AuthSession> call({
    required String email,
    required String password,
  }) =>
      _repository.login(email: email, password: password);
}

