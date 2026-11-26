import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:itoju_mobile/core/helpers/logger.dart';
import 'package:itoju_mobile/core/Storage/secure_store.dart';
import 'package:itoju_mobile/core/Storage/storage_class.dart';
import 'package:itoju_mobile/core/auth/session.dart';

///
final dioProvider = Provider((ref) {
  final dio = Dio();
  dio.options.baseUrl = prodUrl;
  dio.options.headers = {
    "Content-Type": "application/json",
    "Accept": "application/json",
  };
  dio.interceptors.add(AppInterceptor());
  return dio;
});

/// Injected at build time via --dart-define=BASE_URL=...
/// Defaults to the Android-emulator localhost alias for local dev.
const String prodUrl = String.fromEnvironment(
  'BASE_URL',
  // defaultValue: 'http://10.0.2.2:8080/v1/',
  defaultValue: 'https://assistant-marlene-davidoh-6e9342c7.koyeb.app/v1/',
);

final idioProvider = Provider.autoDispose((_) {
  final dio = Dio();
  dio.options.baseUrl = prodUrl;
  dio.options.headers = {"Content-Type": "multipart/form-data"};
  dio.interceptors.add(AppInterceptor());
  return dio;
});

/// Endpoints that answer 401 for a wrong *password*, not an expired session. A
/// typo there must not sign the person out (the sign-in call, for one, carries
/// the existing token when someone turns biometrics on while signed in).
const _passwordCheckPaths = {
  'login',
  'social-login',
  'register',
  'users/change-password',
  'users/password',
  'password-reset',
  'verify-otp',
};

/// Whether a failed request means the session token has expired or been
/// revoked: a 401 on a request that carried the token, other than one of the
/// endpoints above.
bool isSessionExpiry({
  required int? statusCode,
  required String path,
  required bool hadAuthHeader,
}) {
  if (statusCode != 401 || !hadAuthHeader) return false;
  final clean = path.startsWith('/') ? path.substring(1) : path;
  return !_passwordCheckPaths.contains(clean);
}

class AppInterceptor extends Interceptor {
  @override
  Future<void> onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    options.sendTimeout = const Duration(seconds: 30);
    options.connectTimeout = const Duration(seconds: 30);
    options.receiveTimeout = const Duration(seconds: 30);
    debugLog(options.baseUrl + options.path);
    final token = await SecureStore.read(SecureKeys.token) ?? '';
    // Only attach the auth header when we actually have a token, so
    // unauthenticated calls don't send an empty "Bearer ".
    if (token.isNotEmpty) {
      options.headers["Authorization"] = "Bearer $token";
    }
    return super.onRequest(options, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    // Always forward the response; the previous status-code guard could drop
    // it and hang the request until timeout.
    super.onResponse(response, handler);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    debugLog(err);
    // A 401 on a request that carried an auth token usually means the session
    // token is expired/revoked. Offline-first: we DON'T bounce to login — the app
    // keeps working on local data. We just clear the token so cloud sync pauses
    // until the user re-authenticates.
    if (isSessionExpiry(
        statusCode: err.response?.statusCode,
        path: err.requestOptions.path,
        hadAuthHeader: err.requestOptions.headers.containsKey('Authorization'))) {
      _handleUnauthorized();
    }
    super.onError(err, handler);
  }

  static bool _clearing = false;
  Future<void> _handleUnauthorized() async {
    if (_clearing) return;
    _clearing = true;
    // Clears the session token only; local health data is untouched.
    await Session.clearLocal();
    // Remember that the app did this, not the person, so they can be told.
    await HiveStorage.put(HiveKeys.sessionExpired, true);
    _clearing = false;
  }
}
