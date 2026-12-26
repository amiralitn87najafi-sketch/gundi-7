/// No internet / timeout / TLS problem.
class NetworkException implements Exception {
  NetworkException([this.message = 'اتصال اینترنت برقرار نیست']);
  final String message;
  @override
  String toString() => message;
}

/// Firebase Auth refused the request (wrong key, anonymous sign-in disabled…).
class AuthRestException implements Exception {
  AuthRestException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// The Realtime Database answered with an error status.
class RtdbException implements Exception {
  RtdbException(this.status, this.message);
  final int status;
  final String message;
  bool get denied => status == 401 || status == 403;
  @override
  String toString() => 'RTDB $status: $message';
}

/// Problems with a room (wrong code, expired, closed) shown to the user.
class RoomException implements Exception {
  RoomException(this.message);
  final String message;
  @override
  String toString() => message;
}
