import 'package:flutter_test/flutter_test.dart';
import 'package:itoju_mobile/services/dio_provider.dart';

void main() {
  bool expired(String path, {int? status = 401, bool auth = true}) =>
      isSessionExpiry(statusCode: status, path: path, hadAuthHeader: auth);

  group('isSessionExpiry', () {
    test('a 401 on an ordinary request with the token means it has expired', () {
      expect(expired('sync/push'), isTrue);
      expect(expired('sync/pull'), isTrue);
      expect(expired('users/alias'), isTrue);
      expect(expired('/sync/push'), isTrue, reason: 'a leading slash is the same path');
    });

    test('a wrong password must not end the session', () {
      // Change Password with a wrong current password answers 401.
      expect(expired('users/change-password'), isFalse);
      // Turning biometrics on while signed in re-checks the password via login.
      expect(expired('login'), isFalse);
      expect(expired('social-login'), isFalse);
    });

    test('the password-reset calls never end the session either', () {
      for (final p in ['password-reset', 'verify-otp', 'users/password', 'register']) {
        expect(expired(p), isFalse, reason: p);
      }
    });

    test('nothing else counts: other errors, or no token sent', () {
      expect(expired('sync/push', status: 500), isFalse);
      expect(expired('sync/push', status: 403), isFalse);
      expect(expired('sync/push', status: null), isFalse);
      expect(expired('sync/push', auth: false), isFalse);
    });
  });
}
