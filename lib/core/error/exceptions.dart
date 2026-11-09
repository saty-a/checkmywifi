/// Thrown by data sources when a WiFi scan cannot produce a result at all.
///
/// A missing permission is deliberately NOT one of these: it degrades the scan
/// rather than failing it, because the five network probes need no permission
/// and the radio-derived checks report themselves unavailable instead.
class ScanException implements Exception {
  final String message;
  const ScanException([this.message = 'WiFi scan failed.']);

  @override
  String toString() => 'ScanException: $message';
}

/// Thrown by data sources when local cache read/write fails.
class CacheException implements Exception {
  final String message;
  const CacheException([this.message = 'Local storage error.']);

  @override
  String toString() => 'CacheException: $message';
}
