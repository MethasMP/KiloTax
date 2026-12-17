import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Represents an expiring read-only share link for an accountant.
class AccountantShareLink {
  final String token;
  final String fyLabel;
  final DateTime expiresAt;
  final Uri shareUri;

  const AccountantShareLink({
    required this.token,
    required this.fyLabel,
    required this.expiresAt,
    required this.shareUri,
  });
}

/// Manages expiring read-only share tokens for accountants via Supabase.
class AccountantShareService {
  final http.Client _httpClient;
  final String _supabaseUrl;
  final String _supabaseAnonKey;

  AccountantShareService({
    http.Client? httpClient,
    String supabaseUrl = const String.fromEnvironment('SUPABASE_URL'),
    String supabaseAnonKey = const String.fromEnvironment('SUPABASE_ANON_KEY'),
  })  : _httpClient = httpClient ?? http.Client(),
        _supabaseUrl = supabaseUrl,
        _supabaseAnonKey = supabaseAnonKey;

  /// Generates a cryptographically random URL-safe token.
  static String generateToken({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Computes the SHA-256 hex digest stored in `accountant_share_tokens.token_hash`.
  static String hashToken(String token) {
    return sha256.convert(utf8.encode(token)).toString();
  }

  /// Builds the Edge Function URL for the accountant to open.
  Uri buildShareUri(String token) {
    final base = _supabaseUrl.endsWith('/')
        ? _supabaseUrl.substring(0, _supabaseUrl.length - 1)
        : _supabaseUrl;
    return Uri.parse('$base/functions/v1/accountant-share?token=$token');
  }

  /// Obtains a silent anonymous Supabase session (`userId`, `accessToken`)
  /// so guest users can generate expiring share links without signing in.
  Future<({String userId, String accessToken})> signInAnonymously() async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
      throw StateError('Supabase environment is not configured.');
    }

    final uri = Uri.parse('$_supabaseUrl/auth/v1/signup');
    final response = await _httpClient.post(
      uri,
      headers: {
        'apikey': _supabaseAnonKey,
        'Content-Type': 'application/json',
      },
      body: jsonEncode(<String, dynamic>{}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Anonymous sign-in failed (${response.statusCode}): ${response.body}',
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final accessToken = decoded['access_token'] as String?;
    final user = decoded['user'] as Map<String, dynamic>?;
    final userId = user?['id'] as String?;
    if (accessToken == null || userId == null) {
      throw StateError('Anonymous sign-in did not return a valid session.');
    }
    return (userId: userId, accessToken: accessToken);
  }

  /// Creates an expiring share token in Supabase and returns the [AccountantShareLink].
  Future<AccountantShareLink> createShareLink({
    required String userId,
    required String accessToken,
    required String fyLabel,
    Duration ttl = const Duration(days: 14),
  }) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
      throw StateError('Supabase environment is not configured.');
    }

    final token = generateToken();
    final tokenHash = hashToken(token);
    final expiresAt = DateTime.now().toUtc().add(ttl);

    final uri = Uri.parse('$_supabaseUrl/rest/v1/accountant_share_tokens');
    final response = await _httpClient.post(
      uri,
      headers: {
        'apikey': _supabaseAnonKey,
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
        'Prefer': 'return=minimal',
      },
      body: jsonEncode({
        'user_id': userId,
        'token_hash': tokenHash,
        'fy_label': fyLabel,
        'expires_at': expiresAt.toIso8601String(),
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Failed to create accountant share link (${response.statusCode}): ${response.body}',
      );
    }

    return AccountantShareLink(
      token: token,
      fyLabel: fyLabel,
      expiresAt: expiresAt,
      shareUri: buildShareUri(token),
    );
  }
}
