import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ABR Lookup security & proxy architecture', () {
    test('no file in lib/ references abr.business.gov.au directly', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final violations = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        final content = entity.readAsStringSync();
        if (content.contains('abr.business.gov.au')) {
          violations.add(
            '$normalizedPath references abr.business.gov.au directly; '
            'route ABR lookups through AustralianBusinessRegisterService and KILOCLAIM_ABR_PROXY_URL instead.',
          );
        }
      }

      expect(violations, isEmpty);
    });

    test('no file in lib/ embeds or accepts ABR GUID secrets', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final disallowed = RegExp(r'\b(KILOCLAIM_ABR_GUID|ABR_GUID|abrGuid)\b');
      final violations = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalizedPath = entity.path.replaceAll('\\', '/');
        final content = entity.readAsStringSync();
        if (disallowed.hasMatch(content)) {
          violations.add(
            '$normalizedPath references an ABR GUID symbol; '
            'ABR_GUID must remain exclusively in supabase/functions/abr-lookup/index.ts.',
          );
        }
      }

      expect(violations, isEmpty);
    });

    test('abr-lookup Edge Function logs cf-ray and x-support-id on upstream errors',
        () {
      final fnFile = File('supabase/functions/abr-lookup/index.ts');
      expect(fnFile.existsSync(), isTrue);

      final content = fnFile.readAsStringSync();
      expect(content, contains('cf-ray'));
      expect(content, contains('x-support-id'));
      expect(content, contains('User-Agent'));
    });
  });
}
