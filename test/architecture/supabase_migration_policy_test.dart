import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Pure validator for Supabase migration hygiene so `/correct` rules are
/// provably tested against real past mistakes as well as live repo files.
List<String> validateSupabaseMigrations(
  List<({String fileName, String sql})> migrations,
) {
  final violations = <String>[];
  final seenVersions = <String, String>{};
  final legacyShortPrefix = RegExp(r'^(\d{8})_[a-z0-9_]+\.sql$');
  final fullTimestampPrefix = RegExp(r'^(\d{14})_[a-z0-9_]+\.sql$');
  final createTablePattern = RegExp(
    r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?public\.([a-zA-Z0-9_]+)',
    caseSensitive: false,
  );

  for (final migration in migrations) {
    final name = migration.fileName;
    final sql = migration.sql;

    final fullMatch = fullTimestampPrefix.firstMatch(name);
    final shortMatch = legacyShortPrefix.firstMatch(name);

    String? version;
    if (fullMatch != null) {
      version = fullMatch.group(1)!;
    } else if (shortMatch != null) {
      final datePart = shortMatch.group(1)!;
      if (datePart.compareTo('20261108') > 0) {
        violations.add(
          '$name uses an 8-digit prefix after 20261108; '
          'use a strict 14-digit YYYYMMDDHHMMSS timestamp prefix matching `supabase db push`.',
        );
      }
      version = datePart;
    } else {
      violations.add(
        '$name has an invalid migration filename; expected YYYYMMDDHHMMSS_description.sql.',
      );
      continue;
    }

    if (seenVersions.containsKey(version)) {
      violations.add(
        '$name duplicates migration version $version already used by ${seenVersions[version]}.',
      );
    } else {
      seenVersions[version] = name;
    }

    final normalizedVersion = version.padRight(14, '0');
    if (normalizedVersion.compareTo('20261108000000') > 0) {
      for (final match in createTablePattern.allMatches(sql)) {
        final tableName = match.group(1)!;
        final rlsPattern = RegExp(
          'ALTER\\s+TABLE\\s+(?:public\\.)?$tableName\\s+ENABLE\\s+ROW\\s+LEVEL\\s+SECURITY',
          caseSensitive: false,
        );
        if (!rlsPattern.hasMatch(sql)) {
          violations.add(
            '$name creates public.$tableName without `ENABLE ROW LEVEL SECURITY` in the same migration.',
          );
        }
      }
    }

    if (normalizedVersion.compareTo('20261112000300') > 0) {
      final changesSchema = RegExp(
        r'\b(CREATE|ALTER|DROP)\s+(TABLE|VIEW)\b',
        caseSensitive: false,
      ).hasMatch(sql);
      final notifiesPgrst = RegExp(
        r"NOTIFY\s+pgrst\s*,\s*'reload schema'",
        caseSensitive: false,
      ).hasMatch(sql);
      if (changesSchema && !notifiesPgrst) {
        violations.add(
          '$name alters tables/views without `NOTIFY pgrst, \'reload schema\';`.',
        );
      }
    }
  }

  return violations;
}

void main() {
  group('Supabase migration hygiene & sync policy', () {
    test('all repo migrations obey version, RLS, and PostgREST reload rules', () {
      final dir = Directory('supabase/migrations');
      expect(dir.existsSync(), isTrue);

      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      final migrations = files
          .map((f) => (
                fileName: f.uri.pathSegments.last,
                sql: f.readAsStringSync(),
              ))
          .toList();

      final violations = validateSupabaseMigrations(migrations);
      expect(violations, isEmpty);
    });

    test('rejects real past mistakes (short post-20261108 prefix, missing RLS, missing pgrst notify)', () {
      final bad = [
        (
          fileName: '20261215_short_prefix.sql',
          sql: 'CREATE TABLE public.foo (id uuid primary key);',
        ),
      ];
      final violations = validateSupabaseMigrations(bad);
      expect(violations.length, 3);
      expect(violations[0], contains('14-digit YYYYMMDDHHMMSS'));
      expect(violations[1], contains('ENABLE ROW LEVEL SECURITY'));
      expect(violations[2], contains('NOTIFY pgrst'));
    });
  });
}
