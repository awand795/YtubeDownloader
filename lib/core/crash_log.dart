import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Writes uncaught errors to a small on-device log the user can share from
/// Settings. No third-party service is involved, so nothing leaves the phone
/// unless the user taps "Bagikan".
class CrashLog {
  CrashLog._();

  static const _maxBytes = 96 * 1024;
  static File? _cached;

  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      unawaited(record('Flutter', details.exception, details.stack));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(record('Async', error, stack));
      return false;
    };
  }

  static Future<File?> _resolve() async {
    if (_cached != null) return _cached;
    try {
      final dir = await getApplicationSupportDirectory();
      _cached = File('${dir.path}${Platform.pathSeparator}crash.log');
      return _cached;
    } catch (_) {
      return null;
    }
  }

  static Future<void> record(String tag, Object error, StackTrace? stack) async {
    final file = await _resolve();
    if (file == null) return;
    try {
      // Keep the log bounded; the newest crash is the useful one.
      if (await file.exists() && await file.length() > _maxBytes) {
        await file.writeAsString('');
      }
      final entry = '${DateTime.now().toIso8601String()} [$tag] $error\n'
          '${stack?.toString() ?? '(tanpa stack trace)'}\n\n';
      await file.writeAsString(entry, mode: FileMode.append, flush: true);
    } catch (_) {
      // A failed crash log must never crash the app.
    }
  }

  static Future<File?> file() async {
    final resolved = await _resolve();
    if (resolved == null || !await resolved.exists()) return null;
    return resolved;
  }

  static Future<int> size() async {
    final resolved = await file();
    if (resolved == null) return 0;
    return resolved.length();
  }

  static Future<void> clear() async {
    final resolved = await _resolve();
    if (resolved == null) return;
    try {
      if (await resolved.exists()) await resolved.writeAsString('');
    } catch (_) {}
  }
}
