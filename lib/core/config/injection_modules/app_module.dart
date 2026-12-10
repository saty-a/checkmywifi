import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Provides third-party singletons that injectable_generator cannot auto-detect.
@module
abstract class AppModule {
  /// Pre-resolved async singleton — available before [sl.init()] completes.
  @preResolve
  Future<SharedPreferences> get sharedPreferences =>
      SharedPreferences.getInstance();
}
