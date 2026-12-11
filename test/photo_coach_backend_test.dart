import 'dart:convert';

import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('photo review posts only image and language to the authenticated route', () async {
    EntitlementToken.update('example-entitlement');
    addTearDown(() => EntitlementToken.update(null));
    final backend = BackendAIService(
      endpoint: 'https://coach.example.com/',
      clientFactory: () => MockClient.streaming((request, body) async {
        expect(request.url, Uri.parse('https://coach.example.com/photo'));
        expect(request.method, 'POST');
        expect(request.followRedirects, isFalse);
        expect(request.headers['x-datewise-entitlement'], 'example-entitlement');
        expect(jsonDecode(await utf8.decodeStream(body)), {'imageBase64': 'AQID', 'language': 'es'});
        return http.StreamedResponse(Stream.value(utf8.encode('{"headline":"Luz natural"}')), 200);
      }),
    );
    expect(await backend.reviewPhoto([1, 2, 3], spanish: true), {'headline': 'Luz natural'});
  });
}
