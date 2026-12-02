import 'dart:convert';

import 'package:http/http.dart' as http;

import 'account_models.dart';

typedef SchoolAccessTokenProvider = Future<String> Function();

class SchoolApiException implements Exception {
  const SchoolApiException(this.code, this.message, {this.statusCode});

  final String code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'SchoolApiException($code): $message';
}

/// Small authenticated client for trusted school API calls.
///
/// It never stores tokens. The caller supplies a short-lived token from the
/// selected identity provider's secure session storage.
class SchoolApiClient {
  SchoolApiClient({
    required this.baseUri,
    required this.accessTokenProvider,
    http.Client? client,
  }) : _client = client ?? http.Client() {
    if (baseUri.scheme != 'https') {
      throw ArgumentError.value(baseUri, 'baseUri', 'School API must use HTTPS.');
    }
  }

  final Uri baseUri;
  final SchoolAccessTokenProvider accessTokenProvider;
  final http.Client _client;

  Future<AccountContext> fetchAccountContext() async {
    final token = (await accessTokenProvider()).trim();
    if (token.isEmpty) {
      throw const SchoolApiException(
        'authentication_required',
        'Sign in again to continue.',
      );
    }

    final response = await _client.get(
      baseUri.resolve('/v1/me'),
      headers: {
        'authorization': 'Bearer $token',
        'accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      var code = 'school_api_error';
      try {
        final body = jsonDecode(response.body);
        if (body is Map && body['code'] is String) {
          code = body['code'] as String;
        }
      } catch (_) {
        // Do not expose raw server response text.
      }
      throw SchoolApiException(
        code,
        response.statusCode == 401
            ? 'Your session has expired. Sign in again.'
            : 'The school account could not be loaded.',
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException();
      return AccountContext.fromApiJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } catch (_) {
      throw const SchoolApiException(
        'invalid_account_response',
        'The school account response was incomplete or invalid.',
      );
    }
  }

  void close() => _client.close();
}
