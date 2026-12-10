import 'package:get_it/get_it.dart';
import 'package:injectable/injectable.dart';

import 'service_locator.config.dart';

/// Global service locator instance.
final GetIt sl = GetIt.instance;

/// Initialises all dependencies including async singletons from [AppModule].
///
/// Must be called before [runApp] in main.dart.
@InjectableInit()
Future<void> configureDependencies() async {
  await sl.init();
}
