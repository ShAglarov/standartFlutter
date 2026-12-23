import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Budgets for retained decoded images. Live listeners and disk tiles are separate.
void configureImageCache(
  ImageCache cache, {
  bool web = kIsWeb,
  TargetPlatform? platform,
}) {
  final mobile = switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.iOS ||
    TargetPlatform.android ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };
  final (entries, mib) = switch ((web, mobile)) {
    (true, true) => (120, 24),
    (true, false) => (240, 48),
    (false, true) => (320, 64),
    (false, false) => (1000, 100),
  };
  cache
    ..maximumSize = entries
    ..maximumSizeBytes = mib << 20;
}
