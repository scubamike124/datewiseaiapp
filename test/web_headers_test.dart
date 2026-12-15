import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Apache and Netlify protect every route, including legal pages', () {
    const policies = {
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'X-Frame-Options': 'SAMEORIGIN',
      'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
      'Content-Security-Policy':
          "base-uri 'self'; object-src 'none'; frame-ancestors 'self'",
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
    };
    final apache = File('web/.htaccess')
        .readAsStringSync()
        .split('<IfModule mod_headers.c>')
        .last
        .split('<FilesMatch')
        .first;
    final netlify = File('web/_headers')
        .readAsStringSync()
        .split('\n\n')
        .first
        .split('\n');
    expect(netlify.first, '/*');
    for (final entry in policies.entries) {
      expect(netlify, contains('  ${entry.key}: ${entry.value}'));
      expect(
        apache,
        contains('Header always set ${entry.key} "${entry.value}"'),
      );
    }
  });
}
