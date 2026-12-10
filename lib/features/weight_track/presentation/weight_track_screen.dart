import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../data/weight_data.dart';

class WeightTrackScreen extends ConsumerStatefulWidget {
  const WeightTrackScreen({super.key});

  @override
  ConsumerState<WeightTrackScreen> createState() => _WeightTrackScreenState();
}

class _WeightTrackScreenState extends ConsumerState<WeightTrackScreen> {
  final _controller = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(bodyWeightEntriesProvider);
    final redoCandidate = ref.watch(weightRedoProvider);
    final now = ref.watch(weightClockProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('Weight Tracker')),
      body: entriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (entries) => _buildBody(entries, now: now, redoCandidate: redoCandidate),
      ),
    );
  }

  Widget _buildBody(
    List<BodyWeightEntry> entries, {
    required DateTime now,
    required WeightRedoCandidate? redoCandidate,
  }) {
    BodyWeightEntry? todayEntry;
    for (final entry in entries) {
      if (isSameWeightDay(entry.date, now)) {
        todayEntry = entry;
        break;
      }
    }

    final isMorning = now.hour >= 6 && now.hour < 10;
    final todayStr = formatWeightDateOnly(now);
    final double? redoWeight = (todayEntry == null &&
            redoCandidate != null &&
            redoCandidate.dateStr == todayStr)
        ? redoCandidate.weight
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (isMorning && todayEntry == null)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
            ),
            child: const Row(
              children: [
                Icon(Icons.notifications_active, color: Colors.amber, size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "Good morning — time to weigh in!",
                    style: TextStyle(color: Colors.amber, fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        _buildLogCard(entries, todayEntry: todayEntry, redoWeight: redoWeight),
        const SizedBox(height: 24),
        if (entries.length >= 2) ...[
          _buildChart(entries),
          const SizedBox(height: 24),
        ],
        _buildHistory(entries, now: now),
      ],
    );
  }

  Widget _buildLogCard(
    List<BodyWeightEntry> entries, {
    required BodyWeightEntry? todayEntry,
    required double? redoWeight,
  }) {
    final latest = entries.isNotEmpty ? entries.last : null;
    final diff = entries.length >= 2
        ? entries.last.weight - entries[entries.length - 2].weight
        : null;

    final canLogToday = todayEntry == null;
    final canUndoToday = todayEntry != null;
    final canRedoToday = redoWeight != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                const Icon(Icons.monitor_weight, color: Colors.blueAccent, size: 28),
                Text(
                  latest != null ? '${latest.weight} lbs' : 'No entries yet',
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                ),
                if (diff != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (diff <= 0 ? Colors.greenAccent : Colors.redAccent).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${diff > 0 ? '+' : ''}${diff.toStringAsFixed(1)} lbs',
                      style: TextStyle(
                        color: diff <= 0 ? Colors.greenAccent : Colors.redAccent,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
            if (latest != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Last logged: ${DateFormat.yMMMd().format(latest.date)}',
                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
            if (todayEntry != null)
              Container(
                key: const ValueKey('weight_logged_today_banner'),
                margin: const EdgeInsets.only(top: 14),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.tealAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline, color: Colors.tealAccent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Logged for today (${todayEntry.weight} lbs). Only one log per day is allowed.',
                        style: const TextStyle(
                          color: Colors.tealAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('weight_input_field'),
                    controller: _controller,
                    enabled: canLogToday && !_isSubmitting,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onSubmitted: (canLogToday && !_isSubmitting) ? (_) => _logWeight() : null,
                    decoration: InputDecoration(
                      hintText: canLogToday ? 'Weight (lbs)' : 'Already logged for today',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: canLogToday ? 0.06 : 0.03),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    ),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  key: const ValueKey('weight_log_button'),
                  onPressed: (canLogToday && !_isSubmitting) ? _logWeight : null,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  ),
                  child: Text(canLogToday ? 'Log' : 'Logged'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('weight_undo_button'),
                    onPressed: (canUndoToday && !_isSubmitting) ? _undoToday : null,
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text(
                      'Undo today',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.orangeAccent,
                      side: BorderSide(
                        color: (canUndoToday && !_isSubmitting)
                            ? Colors.orangeAccent.withValues(alpha: 0.6)
                            : Colors.white12,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('weight_redo_button'),
                    onPressed: (canRedoToday && !_isSubmitting) ? _redoToday : null,
                    icon: const Icon(Icons.redo_rounded, size: 18),
                    label: Text(
                      redoWeight != null ? 'Redo ($redoWeight)' : 'Redo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.tealAccent,
                      side: BorderSide(
                        color: (canRedoToday && !_isSubmitting)
                            ? Colors.tealAccent.withValues(alpha: 0.6)
                            : Colors.white12,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(List<BodyWeightEntry> entries) {
    final spots = entries.asMap().entries.map((e) {
      return FlSpot(e.key.toDouble(), e.value.weight);
    }).toList();

    final weights = entries.map((e) => e.weight).toList();
    final minW = weights.reduce((a, b) => a < b ? a : b);
    final maxW = weights.reduce((a, b) => a > b ? a : b);
    final padding = (maxW - minW) * 0.15;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Progress', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: Colors.white.withValues(alpha: 0.06),
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 44,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}',
                          style: const TextStyle(color: Colors.white38, fontSize: 11),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: entries.length > 8 ? (entries.length / 5).ceilToDouble() : 1,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= entries.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              DateFormat('M/d').format(entries[idx].date),
                              style: const TextStyle(color: Colors.white38, fontSize: 10),
                            ),
                          );
                        },
                      ),
                    ),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  borderData: FlBorderData(show: false),
                  minY: minW - padding - 1,
                  maxY: maxW + padding + 1,
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: Colors.blueAccent,
                      barWidth: 2.5,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                          radius: 3.5,
                          color: Colors.blueAccent,
                          strokeWidth: 1.5,
                          strokeColor: Colors.white24,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: Colors.blueAccent.withValues(alpha: 0.08),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistory(List<BodyWeightEntry> entries, {required DateTime now}) {
    if (entries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(
            child: Text('No weight entries yet.\nLog your first weigh-in above!',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38)),
          ),
        ),
      );
    }

    final reversed = entries.reversed.toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('History', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ...reversed.map((e) {
              final isToday = isSameWeightDay(e.date, now);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              DateFormat.yMMMd().format(e.date),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70, fontSize: 14),
                            ),
                          ),
                          if (isToday) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.tealAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Today',
                                style: TextStyle(
                                  color: Colors.tealAccent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${e.weight} lbs',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await action();
    } on WeightAlreadyLoggedException {
      if (mounted) {
        _showSnack("Already logged for today. Undo today's log to change it.");
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _logWeight() async {
    if (_isSubmitting) return;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final weight = double.tryParse(text);
    if (weight == null || !weight.isFinite || weight <= 0) {
      _showSnack('Enter a valid weight');
      return;
    }

    await _runAction(() async {
      await ref.read(weightTrackControllerProvider).logToday(weight);
      _controller.clear();
      if (mounted) {
        FocusScope.of(context).unfocus();
        _showSnack('Logged ${weight.toStringAsFixed(1)} lbs');
      }
    });
  }

  Future<void> _undoToday() async {
    await _runAction(() async {
      final deleted = await ref.read(weightTrackControllerProvider).undoToday();
      if (deleted != null && mounted) {
        _showSnack("Undid today's log (${deleted.weight.toStringAsFixed(1)} lbs)");
      }
    });
  }

  Future<void> _redoToday() async {
    await _runAction(() async {
      final restored = await ref.read(weightTrackControllerProvider).redoToday();
      if (restored != null && mounted) {
        _controller.clear();
        FocusScope.of(context).unfocus();
        _showSnack("Restored today's log (${restored.weight.toStringAsFixed(1)} lbs)");
      }
    });
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
