import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/services/engine/tax_email_dispatch_service.dart';
import 'support/fake_email_sender_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late FakeEmailSenderPlatform emailSender;
  late Object previousPlatform;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tax-mail-test-');
    emailSender = FakeEmailSenderPlatform();
    previousPlatform = FakeEmailSenderPlatform.install(emailSender);
  });
  tearDown(() async {
    FakeEmailSenderPlatform.restore(previousPlatform as dynamic);
    await temp.delete(recursive: true);
  });

  Future<EmailDispatchResult> dispatch(List<String> paths) =>
      TaxEmailDispatchService.dispatchTaxPackEmail(
          attachmentPaths: paths,
          subject: 'Review records',
          body: 'Package attached');

  test('hands every requested nonempty attachment to the native composer',
      () async {
    final file =
        await File('${temp.path}/pack.zip').writeAsBytes([80, 75, 3, 4]);
    expect(await dispatch([file.path]), EmailDispatchResult.sentViaMailApp);
    expect(emailSender.sent.single.attachmentPaths, [file.path]);
    expect(emailSender.sent.single.subject, 'Review records');
  });

  test(
      'does not open a composer with missing, empty, or silently dropped attachments',
      () async {
    final valid =
        await File('${temp.path}/valid.zip').writeAsString('nonempty');
    final empty = await File('${temp.path}/empty.zip').writeAsString('');
    for (final paths in <List<String>>[
      [],
      [empty.path],
      [valid.path, '${temp.path}/missing.zip'],
    ]) {
      expect(await dispatch(paths), EmailDispatchResult.failed);
    }
    expect(emailSender.sent, isEmpty);
  });
}
