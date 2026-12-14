// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// InjectableConfigGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:checkmywifi/core/config/injection_modules/app_module.dart'
    as _i353;
import 'package:checkmywifi/features/history/data/datasources/history_local_datasource.dart'
    as _i462;
import 'package:checkmywifi/features/history/data/repositories/history_repository_impl.dart'
    as _i571;
import 'package:checkmywifi/features/history/domain/repositories/history_repository.dart'
    as _i262;
import 'package:checkmywifi/features/history/domain/usecases/clear_history_usecase.dart'
    as _i517;
import 'package:checkmywifi/features/history/domain/usecases/get_scan_history_usecase.dart'
    as _i851;
import 'package:checkmywifi/features/history/domain/usecases/save_scan_result_usecase.dart'
    as _i235;
import 'package:checkmywifi/features/history/presentation/bloc/history_bloc.dart'
    as _i81;
import 'package:checkmywifi/features/onboarding/presentation/bloc/onboarding_bloc.dart'
    as _i155;
import 'package:checkmywifi/features/security_report/presentation/bloc/security_report_bloc.dart'
    as _i548;
import 'package:checkmywifi/features/wifi_scan/data/datasources/permission_handler_scan_gate.dart'
    as _i751;
import 'package:checkmywifi/features/wifi_scan/data/datasources/wifi_scan_service.dart'
    as _i212;
import 'package:checkmywifi/features/wifi_scan/data/repositories/wifi_scan_repository_impl.dart'
    as _i450;
import 'package:checkmywifi/features/wifi_scan/domain/repositories/scan_permission_gate.dart'
    as _i506;
import 'package:checkmywifi/features/wifi_scan/domain/repositories/wifi_scan_repository.dart'
    as _i285;
import 'package:checkmywifi/features/wifi_scan/domain/usecases/calculate_security_score_usecase.dart'
    as _i1045;
import 'package:checkmywifi/features/wifi_scan/domain/usecases/perform_wifi_scan_usecase.dart'
    as _i262;
import 'package:checkmywifi/features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart'
    as _i765;
import 'package:get_it/get_it.dart' as _i174;
import 'package:injectable/injectable.dart' as _i526;
import 'package:shared_preferences/shared_preferences.dart' as _i460;

extension GetItInjectableX on _i174.GetIt {
  // initializes the registration of main-scope dependencies inside of GetIt
  Future<_i174.GetIt> init({
    String? environment,
    _i526.EnvironmentFilter? environmentFilter,
  }) async {
    final gh = _i526.GetItHelper(this, environment, environmentFilter);
    final appModule = _$AppModule();
    await gh.factoryAsync<_i460.SharedPreferences>(
      () => appModule.sharedPreferences,
      preResolve: true,
    );
    gh.factory<_i548.SecurityReportBloc>(() => _i548.SecurityReportBloc());
    gh.lazySingleton<_i1045.CalculateSecurityScoreUseCase>(
      () => const _i1045.CalculateSecurityScoreUseCase(),
    );
    gh.factory<_i155.OnboardingBloc>(
      () => _i155.OnboardingBloc(gh<_i460.SharedPreferences>()),
    );
    gh.lazySingleton<_i462.HistoryLocalDataSource>(
      () => _i462.HistoryLocalDataSource(gh<_i460.SharedPreferences>()),
    );
    gh.lazySingleton<_i506.ScanPermissionGate>(
      () => const _i751.PermissionHandlerScanGate(),
    );
    gh.lazySingleton<_i212.WifiScanService>(
      () => _i212.WifiScanService(gh<_i506.ScanPermissionGate>()),
    );
    gh.lazySingleton<_i262.HistoryRepository>(
      () => _i571.HistoryRepositoryImpl(gh<_i462.HistoryLocalDataSource>()),
    );
    gh.lazySingleton<_i285.WifiScanRepository>(
      () => _i450.WifiScanRepositoryImpl(
        gh<_i212.WifiScanService>(),
        gh<_i1045.CalculateSecurityScoreUseCase>(),
      ),
    );
    gh.lazySingleton<_i517.ClearHistoryUseCase>(
      () => _i517.ClearHistoryUseCase(gh<_i262.HistoryRepository>()),
    );
    gh.lazySingleton<_i851.GetScanHistoryUseCase>(
      () => _i851.GetScanHistoryUseCase(gh<_i262.HistoryRepository>()),
    );
    gh.lazySingleton<_i235.SaveScanResultUseCase>(
      () => _i235.SaveScanResultUseCase(gh<_i262.HistoryRepository>()),
    );
    gh.lazySingleton<_i262.PerformWifiScanUseCase>(
      () => _i262.PerformWifiScanUseCase(gh<_i285.WifiScanRepository>()),
    );
    gh.factory<_i81.HistoryBloc>(
      () => _i81.HistoryBloc(
        gh<_i851.GetScanHistoryUseCase>(),
        gh<_i517.ClearHistoryUseCase>(),
      ),
    );
    gh.lazySingleton<_i765.WifiScanBloc>(
      () => _i765.WifiScanBloc(
        gh<_i262.PerformWifiScanUseCase>(),
        gh<_i235.SaveScanResultUseCase>(),
        gh<_i851.GetScanHistoryUseCase>(),
        gh<_i506.ScanPermissionGate>(),
      ),
    );
    return this;
  }
}

class _$AppModule extends _i353.AppModule {}
