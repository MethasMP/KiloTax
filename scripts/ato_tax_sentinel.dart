import 'dart:io';

/// Legacy entry point. Delegate to the sole report-only implementation.
Future<void> main(List<String> args) async {
  final script = File.fromUri(Platform.script).parent.uri
      .resolve('ato_sentinel.py');
  final process = await Process.start('python3', [
    script.toFilePath(),
    ...args,
  ], mode: ProcessStartMode.inheritStdio);
  exitCode = await process.exitCode;
}
