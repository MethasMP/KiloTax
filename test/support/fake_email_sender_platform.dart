// ignore_for_file: depend_on_referenced_packages
import 'package:flutter_email_sender_platform_interface/flutter_email_sender_platform_interface.dart';

class FakeEmailSenderPlatform extends FlutterEmailSenderPlatform {
  final sent = <Email>[];

  static FlutterEmailSenderPlatform install(FakeEmailSenderPlatform fake) {
    final previous = FlutterEmailSenderPlatform.instance;
    FlutterEmailSenderPlatform.instance = fake;
    return previous;
  }

  static void restore(FlutterEmailSenderPlatform previous) {
    FlutterEmailSenderPlatform.instance = previous;
  }

  @override
  Future<void> send(Email email) async {
    sent.add(email);
  }

  @override
  Future<EmailCapabilities> getCapabilities() async =>
      const EmailCapabilities.none();
}
