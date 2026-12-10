import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../features/history/presentation/bloc/history_bloc.dart';
import '../../../features/history/presentation/pages/history_page.dart';
import '../../../features/onboarding/presentation/bloc/onboarding_bloc.dart';
import '../../../features/onboarding/presentation/pages/onboarding_page.dart';
import '../../../features/security_report/presentation/pages/security_report_page.dart';
import '../../../features/wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import '../../../features/wifi_scan/presentation/pages/dashboard_page.dart';
import '../../../features/wifi_scan/presentation/pages/nearby_page.dart';
import '../../../features/wifi_scan/presentation/widgets/rescan_on_resume.dart';
import '../injection_modules/service_locator.dart';
import '../../constants/app_colors.dart';

// ── Route paths ───────────────────────────────────────────────────────────────

abstract final class AppRoutes {
  static const String onboarding = '/onboarding';
  static const String home = '/home';
  static const String reports = '/reports';
  static const String history = '/history';
  static const String nearby = '/nearby';
}

// ── Router ────────────────────────────────────────────────────────────────────

final appRouter = GoRouter(
  initialLocation: AppRoutes.home,
  redirect: _globalRedirect,
  routes: [
    GoRoute(
      path: AppRoutes.onboarding,
      builder: (context, state) => BlocProvider(
        create: (_) => sl<OnboardingBloc>(),
        child: const OnboardingPage(),
      ),
    ),
    ShellRoute(
      builder: (context, state, child) => MultiBlocProvider(
        providers: [
          // WifiScanBloc is a @lazySingleton: the Dashboard and the Reports
          // tab must read the same scan result, so it is provided by value
          // rather than constructed per shell build.
          BlocProvider.value(value: sl<WifiScanBloc>()),
          // HistoryBloc is a factory, but one instance lives for the whole
          // shell so the History tab keeps its list across tab changes.
          BlocProvider(create: (_) => sl<HistoryBloc>()),
        ],
        // Push the refresh instead of polling: the History tab is reloaded
        // whenever a scan actually wrote a new entry, whether or not that tab
        // happens to be mounted. historySaved == false means the bloc skipped
        // a scan that repeats the last entry, so there is nothing new to
        // reload.
        child: BlocListener<WifiScanBloc, WifiScanState>(
          listenWhen: (previous, current) =>
              current is WifiScanSuccess && current.historySaved,
          listener: (context, state) =>
              context.read<HistoryBloc>().add(const HistoryLoadRequested()),
          child: RescanOnResume(
            child: _ScaffoldWithBottomNav(state: state, child: child),
          ),
        ),
      ),
      routes: [
        GoRoute(
          path: AppRoutes.home,
          builder: (context, state) => const DashboardPage(),
        ),
        GoRoute(
          path: AppRoutes.reports,
          // No `extra`: a tab tap carries none, which is why the report used
          // to be empty right after a scan. The page reads the shared
          // WifiScanBloc instead.
          builder: (context, state) => const SecurityReportPage(),
        ),
        GoRoute(
          path: AppRoutes.history,
          builder: (context, state) => const HistoryPage(),
        ),
        GoRoute(
          path: AppRoutes.nearby,
          builder: (context, state) => const NearbyPage(),
        ),
      ],
    ),
  ],
);

// ── Redirect logic ────────────────────────────────────────────────────────────

Future<String?> _globalRedirect(
    BuildContext context, GoRouterState state) async {
  final prefs = sl<SharedPreferences>();
  final onboardingDone = prefs.getBool('onboarding_complete') ?? false;
  final path = state.uri.path;

  if (!onboardingDone && !path.startsWith(AppRoutes.onboarding)) {
    return AppRoutes.onboarding;
  }
  // Onboarding is done: never show it again, even if something navigates
  // straight to it.
  if (onboardingDone && path.startsWith(AppRoutes.onboarding)) {
    return AppRoutes.home;
  }
  return null;
}

// ── Bottom navigation shell ───────────────────────────────────────────────────

class _ScaffoldWithBottomNav extends StatelessWidget {
  const _ScaffoldWithBottomNav({required this.child, required this.state});

  final Widget child;
  final GoRouterState state;

  /// Every shell destination, in bar order. /nearby is a tab in its own right:
  /// it only needs the same permissions as a scan, so it must stay reachable
  /// when a scan fails or permission is refused.
  static const _tabs = [
    AppRoutes.home,
    AppRoutes.reports,
    AppRoutes.history,
    AppRoutes.nearby,
  ];

  int get _currentIndex {
    final path = state.uri.path;
    final idx = _tabs.indexWhere((t) => path.startsWith(t));
    return idx < 0 ? 0 : idx;
  }

  @override
  Widget build(BuildContext context) {
    final index = _currentIndex;
    return PopScope(
      // Tab taps use go(), so the shell holds a single page and a system back
      // would otherwise leave the app from any tab. Off Home, back returns to
      // Home; on Home it pops as usual.
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(AppRoutes.home);
      },
      child: Scaffold(
        body: child,
        bottomNavigationBar: _GlassNavBar(
          currentIndex: index,
          onTap: (i) => context.go(_tabs[i]),
        ),
      ),
    );
  }
}

class _GlassNavBar extends StatelessWidget {
  const _GlassNavBar({required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const _items = [
    (icon: Icons.home_rounded, label: 'Home'),
    (icon: Icons.analytics_rounded, label: 'Reports'),
    (icon: Icons.history_rounded, label: 'History'),
    (icon: Icons.wifi_find_rounded, label: 'Nearby'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.containerBackground,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(_items.length, (i) {
              final item = _items[i];
              final isActive = i == currentIndex;
              return GestureDetector(
                onTap: () => onTap(i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.safeGreen.withValues(alpha: 0.15)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.icon,
                        color: isActive
                            ? AppColors.safeGreen
                            : AppColors.textSecondary,
                        size: 22,
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 6),
                        Text(
                          item.label,
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(
                                color: AppColors.safeGreen,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
