import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the marketing landing page (web/landing.html): no unsupported claims,
/// the App Store button stays inactive until the owner sets APP_STORE_URL, and
/// every coach image and legal link it uses exists.
void main() {
  final html = File('web/landing.html').readAsStringSync();

  test('has no unsupported performance claims', () {
    for (final bad in ['+34%', '34%', 'more matches', 'guarantee', 'testimonial']) {
      expect(html.toLowerCase().contains(bad.toLowerCase()), isFalse, reason: bad);
    }
  });

  test('App Store button is inactive until APP_STORE_URL is set', () {
    expect(html, contains('var APP_STORE_URL = "";'));
    expect(html, isNot(contains('apps.apple.com')));
  });

  test('names all four coaches and uses their own images', () {
    for (final c in ['ava', 'ethan', 'sofia', 'diego']) {
      expect(File('web/img/$c.jpg').existsSync(), isTrue, reason: c);
      expect(html, contains('src="img/$c.jpg"'));
    }
  });

  test('footer links to the legal and support pages', () {
    for (final f in ['web/privacy.html', 'web/terms.html', 'web/support.html', 'web/privacy-es.html', 'web/terms-es.html', 'web/support-es.html']) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
    for (final l in ['/privacy-policy', '/terms-of-service', '/support.html', '/privacy-es.html', '/terms-es.html', '/support-es.html']) {
      expect(html, contains('href="$l"'));
    }
  });
}
