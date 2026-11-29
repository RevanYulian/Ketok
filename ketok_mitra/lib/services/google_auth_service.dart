import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GoogleAuthService {
  GoogleAuthService._();

  static const String _defaultWebClientId =
      '768547011700-1ijtd6vttb286djue7rqdd74nelo3cli.apps.googleusercontent.com';

  static bool _initialized = false;

  static String get _webClientId {
    final fromEnv = dotenv.env['GOOGLE_WEB_CLIENT_ID']?.trim();
    return (fromEnv != null && fromEnv.isNotEmpty)
        ? fromEnv
        : _defaultWebClientId;
  }

  static bool get _isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: _webClientId,
    );
    _initialized = true;
  }

  /// Login/daftar menggunakan Google Native Sign-In di Android/iOS (`signInWithIdToken`)
  /// atau OAuth browser di Web/Desktop. Mengembalikan `false` jika dibatalkan oleh pengguna.
  static Future<bool> signInWithGoogle({
    required SupabaseClient client,
    required String mobileRedirectUrl,
  }) async {
    if (_isMobileNative) {
      await _ensureInitialized();
      try {
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw const AuthException('Google ID Token tidak ditemukan.');
        }

        String? accessToken;
        try {
          final authz = await account.authorizationClient
              .authorizationForScopes(const ['email', 'profile']);
          accessToken = authz?.accessToken;
        } catch (_) {}

        await client.auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: idToken,
          accessToken: accessToken,
        );
        return true;
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled) {
          return false;
        }
        throw AuthException(e.description ?? 'Login Google gagal (${e.code.name}).');
      }
    }

    await client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? null : mobileRedirectUrl,
      authScreenLaunchMode:
          kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
    );
    return true;
  }

  static Future<void> signOut() async {
    if (!_isMobileNative || !_initialized) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }
}
