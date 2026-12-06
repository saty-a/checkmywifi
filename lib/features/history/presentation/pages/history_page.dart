import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../wifi_scan/domain/wifi_capability_parser.dart';
import '../../../wifi_scan/presentation/bloc/wifi_scan_bloc.dart';
import '../../domain/entities/scan_history_entry.dart';
import '../bloc/history_bloc.dart';
import '../widgets/history_list_item.dart';
import '../widgets/trend_gauge_widget.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  @override
  void initState() {
    super.initState();
    // The bloc is provided by the shell and survives tab changes, so reloading
    // on every mount would just re-read the same list; a scan completed while
    // this page was off screen arrives through the WifiScanBloc listener below.
    if (context.read<HistoryBloc>().state is HistoryInitial) {
      context.read<HistoryBloc>().add(const HistoryLoadRequested());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: MultiBlocListener(
          listeners: [
            // A scan run on the dashboard writes a new entry; pull it in here
            // instead of waiting for a remount that may never happen.
            BlocListener<WifiScanBloc, WifiScanState>(
              listenWhen: (_, current) =>
                  current is WifiScanSuccess && current.historySaved,
              listener: (context, _) =>
                  context.read<HistoryBloc>().add(const HistoryLoadRequested()),
            ),
            BlocListener<HistoryBloc, HistoryState>(
              listenWhen: (_, current) =>
                  current is HistoryLoaded && current.justCleared,
              listener: (context, _) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text(AppStrings.historyCleared)),
                );
              },
            ),
          ],
          child: BlocBuilder<HistoryBloc, HistoryState>(
            builder: (context, state) {
              return switch (state) {
                HistoryInitial() || HistoryLoading() => const Center(
                    child: CircularProgressIndicator(
                      color: AppColors.safeGreen,
                    ),
                  ),
                HistoryFailure(:final message) => _ErrorView(message: message),
                HistoryLoaded(:final entries) => _LoadedView(entries: entries),
              };
            },
          ),
        ),
      ),
    );
  }
}

class _LoadedView extends StatelessWidget {
  const _LoadedView({required this.entries});

  final List<ScanHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final stats = _HistoryStats.from(entries);

    return RefreshIndicator(
      color: AppColors.safeGreen,
      backgroundColor: AppColors.containerBackground,
      onRefresh: () => _reload(context),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Header(canClear: entries.isNotEmpty),
                  if (entries.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    TrendGaugeWidget(
                      averageScore: stats.averageScore,
                      trendPoints: stats.trendPoints,
                      scoredEntryCount: stats.scoredCount,
                    ),
                    if (stats.best != null) ...[
                      const SizedBox(height: 24),
                      _FeaturedCard(entry: stats.best!),
                    ],
                    const SizedBox(height: 24),
                    Text(
                      AppStrings.historyAllConnections,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
          if (entries.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyView(),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              sliver: SliverList.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) => HistoryListItem(
                  entry: entries[index],
                  onTap: () => _showDetails(context, entries[index]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _reload(BuildContext context) async {
    final bloc = context.read<HistoryBloc>();
    bloc.add(const HistoryLoadRequested());
    // Hold the spinner until the read actually lands, success or failure.
    await bloc.stream.firstWhere((state) => state is! HistoryLoading);
  }

  void _showDetails(BuildContext context, ScanHistoryEntry entry) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.containerBackground,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _EntryDetailSheet(entry: entry),
    );
  }
}

/// Averages and trend over the stored scans.
///
/// Entries that recorded no score are skipped rather than counted as zero, and
/// the trend is only computed once there are enough scored entries to split
/// into a recent and an earlier half — below that it stays null and the gauge
/// says there is no trend to report.
class _HistoryStats {
  const _HistoryStats({
    required this.averageScore,
    required this.trendPoints,
    required this.scoredCount,
    required this.best,
  });

  factory _HistoryStats.from(List<ScanHistoryEntry> entries) {
    final scored = entries.where((e) => e.score != null).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    if (scored.isEmpty) {
      return const _HistoryStats(
        averageScore: null,
        trendPoints: null,
        scoredCount: 0,
        best: null,
      );
    }

    final average = _mean(scored).round();
    final best = scored.reduce((a, b) => a.score! >= b.score! ? a : b);

    // Fewer than four scored scans cannot support a trend: two halves of one
    // sample each is noise, and a single entry has nothing to compare against.
    int? trend;
    if (scored.length >= _minimumTrendSamples) {
      final half = scored.length ~/ 2;
      final recent = _mean(scored.take(half).toList());
      final older = _mean(scored.skip(half).toList());
      trend = (recent - older).round();
    }

    return _HistoryStats(
      averageScore: average,
      trendPoints: trend,
      scoredCount: scored.length,
      best: best,
    );
  }

  static const int _minimumTrendSamples = 4;

  final int? averageScore;
  final int? trendPoints;
  final int scoredCount;
  final ScanHistoryEntry? best;

  static double _mean(List<ScanHistoryEntry> entries) =>
      entries.map((e) => e.score!).reduce((a, b) => a + b) / entries.length;
}

class _Header extends StatelessWidget {
  const _Header({required this.canClear});

  final bool canClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            AppStrings.historyTitle,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        if (canClear)
          IconButton(
            onPressed: () => _confirmClear(context),
            icon: const Icon(Icons.delete_outline_rounded),
            color: AppColors.textSecondary,
            tooltip: AppStrings.historyClear,
          ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final bloc = context.read<HistoryBloc>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.containerBackground,
        title: const Text(AppStrings.historyClearConfirmTitle),
        content: const Text(AppStrings.historyClearConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              AppStrings.historyClearConfirm,
              style: TextStyle(color: AppColors.dangerRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      bloc.add(const HistoryClearRequested());
    }
  }
}

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({required this.entry});

  final ScanHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    // Only ever built for an entry that recorded a score.
    final score = entry.score!;
    final color = AppColors.scoreColor(score);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.2),
            AppColors.containerBackground,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.star_rounded, color: color, size: 26),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.historyFeaturedLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        letterSpacing: 0.8,
                      ),
                ),
                Text(
                  entry.ssid ?? AppStrings.dashboardUnknownNetwork,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$score${AppStrings.dashboardScoreOutOf} '
                  '${AppStrings.historyIntegrityRating}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: color,
                      ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              AppColors.scoreLabel(score),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Exactly the fields this scan recorded — no re-rendered security report,
/// because the checks themselves are not persisted per entry.
class _EntryDetailSheet extends StatelessWidget {
  const _EntryDetailSheet({required this.entry});

  final ScanHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final score = entry.score;
    final rows = <(String, String)>[
      (
        AppStrings.historyIntegrityRating,
        score == null
            ? AppStrings.historyScoreUnavailable
            : '$score${AppStrings.dashboardScoreOutOf} '
                '(${AppColors.scoreLabel(score)})',
      ),
      (
        AppStrings.dashboardSecurityLabel,
        entry.securityType ?? AppStrings.historySecurityUnavailable,
      ),
      if (entry.bssid != null)
        (AppStrings.dashboardBssidLabel, entry.bssid!),
      if (entry.ipAddress != null)
        (AppStrings.dashboardIpLabel, entry.ipAddress!),
      if (entry.band != null) (AppStrings.dashboardBandLabel, entry.band!),
      if (entry.channel != null)
        (AppStrings.dashboardChannelLabel, '${entry.channel}'),
      if (entry.signalDbm != null)
        (
          AppStrings.dashboardSignalLabel,
          AppStrings.signalWithQuality(
              entry.signalDbm!, WifiCapabilityParser.signalQualityOf(entry.signalDbm!)),
        ),
      if (entry.checksMeasured > 0)
        (
          AppStrings.reportChecksSection,
          AppStrings.checksPassed(entry.checksPassed, entry.checksMeasured),
        ),
      if (entry.checksUnavailable > 0)
        (
          AppStrings.checkUnavailable,
          AppStrings.checksUnavailableCount(entry.checksUnavailable),
        ),
      (AppStrings.historyRecordedLabel,
          entry.timestamp.toLocal().toString()),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.ssid ?? AppStrings.dashboardUnknownNetwork,
              style: Theme.of(context).textTheme.titleLarge,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              AppStrings.historyDetails,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: 16),
            for (final (label, value) in rows) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        value,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(AppStrings.close),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.history_rounded,
                color: AppColors.textSecondary, size: 48),
            const SizedBox(height: 12),
            Text(
              AppStrings.historyNoDataTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.historyNoDataBody,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded,
              color: AppColors.dangerRed, size: 48),
          const SizedBox(height: 12),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => context
                .read<HistoryBloc>()
                .add(const HistoryLoadRequested()),
            child: const Text(AppStrings.retry),
          ),
        ],
      ),
    );
  }
}
