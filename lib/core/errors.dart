/// Kesalahan domain yang aman ditampilkan ke pengguna.
class AppException implements Exception {
  AppException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}

class ValidationException extends AppException {
  ValidationException(super.message) : super(code: 'VALIDATION');
}

class AuthException extends AppException {
  AuthException(super.message, {super.code});
}

class PermissionException extends AppException {
  PermissionException([super.message = 'Anda tidak memiliki izin untuk tindakan ini.'])
      : super(code: 'PERMISSION');
}

class NotFoundException extends AppException {
  NotFoundException(super.message) : super(code: 'NOT_FOUND');
}

class InsufficientStockException extends AppException {
  InsufficientStockException(super.message) : super(code: 'INSUFFICIENT_STOCK');
}
