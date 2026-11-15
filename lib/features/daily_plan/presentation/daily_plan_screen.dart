import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/shared_prefs.dart';
import '../../../core/services/notification_service.dart';
import '../data/daily_plan_data.dart';
import '../../micro_macro_calorie_track/domain/nutrition.dart';

// --- State ---
class DetailStrikethroughNotifier extends Notifier<Map<String, Set<int>>> {
  @override
  Map<String, Set<int>> build() {
    final prefs = SharedPrefsLogic.instance;
    final Map<String, Set<int>> stateMap = {};

    final now = DateTime.now().subtract(const Duration(hours: 2));
    final currentWeekday = now.weekday;

    final List<String> dayKeys = [DailyPlanData.mon, DailyPlanData.tue, DailyPlanData.wed, DailyPlanData.thu, DailyPlanData.fri, DailyPlanData.sat, DailyPlanData.sun];

    for (int i = 0; i < 7; i++) {
      final dayKey = dayKeys[i];
      final tabWeekday = i + 1;

      DateTime targetDate;
      final differenceInDays = tabWeekday <= currentWeekday
          ? (currentWeekday - tabWeekday)
          : (7 - (tabWeekday - currentWeekday));

      if (tabWeekday <= currentWeekday) {
        targetDate = now.subtract(Duration(days: currentWeekday - tabWeekday));
      } else {
        targetDate = now.subtract(Duration(days: 7 - (tabWeekday - currentWeekday)));
      }

      final targetDateStr = '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';

      final savedTargetDateStr = prefs.getString('strike_target_date_$dayKey');

      if (savedTargetDateStr != targetDateStr || differenceInDays > 5) {
        prefs.remove('strike_$dayKey');
        prefs.setString('strike_target_date_$dayKey', targetDateStr);
        stateMap[dayKey] = {};
      } else {
        final saved = prefs.getStringList('strike_$dayKey');
        if (saved != null) {
          stateMap[dayKey] = saved.map((e) => int.tryParse(e) ?? -1).where((e) => e >= 0).toSet();
        } else {
          stateMap[dayKey] = {};
        }
      }
    }

    return stateMap;
  }

  /// Toggle strikethrough for a specific detail bullet.
  /// [compositeIndex] is a unique int encoding: itemIndex * 100 + detailIndex
  void toggleDetail(String dayKey, int compositeIndex) {
    final newStateMap = Map<String, Set<int>>.from(state.map((k, v) => MapEntry(k, Set<int>.from(v))));
    final daySet = newStateMap[dayKey] ?? {};
    if (daySet.contains(compositeIndex)) {
      daySet.remove(compositeIndex);
    } else {
      daySet.add(compositeIndex);
    }
    newStateMap[dayKey] = daySet;
    state = newStateMap;

    SharedPrefsLogic.instance.setStringList('strike_$dayKey', daySet.map((e) => e.toString()).toList());
  }
}

final detailStrikethroughProvider = NotifierProvider<DetailStrikethroughNotifier, Map<String, Set<int>>>(DetailStrikethroughNotifier.new);

class WaterTrackerNotifier extends Notifier<Map<String, List<bool>>> {
  @override
  Map<String, List<bool>> build() {
    final prefs = SharedPrefsLogic.instance;
    final Map<String, List<bool>> stateMap = {};

    final now = DateTime.now().subtract(const Duration(hours: 2));
    final currentWeekday = now.weekday;

    final List<String> dayKeys = [DailyPlanData.mon, DailyPlanData.tue, DailyPlanData.wed, DailyPlanData.thu, DailyPlanData.fri, DailyPlanData.sat, DailyPlanData.sun];

    for (int i = 0; i < 7; i++) {
      final dayKey = dayKeys[i];
      final tabWeekday = i + 1; // 1 to 7

      DateTime targetDate;
      final differenceInDays = tabWeekday <= currentWeekday
          ? (currentWeekday - tabWeekday)
          : (7 - (tabWeekday - currentWeekday));

      if (tabWeekday <= currentWeekday) {
        targetDate = now.subtract(Duration(days: currentWeekday - tabWeekday));
      } else {
        targetDate = now.subtract(Duration(days: 7 - (tabWeekday - currentWeekday)));
      }

      final targetDateStr = '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';
      
      final savedTargetDateStr = prefs.getString('water_target_date_$dayKey');
      final bottlesCount = DailyPlanData.waterBottles[dayKey] ?? 0;
      
      if (savedTargetDateStr != targetDateStr || differenceInDays > 4) {
        // Target date changed (a week has passed for this specific day) or > 4 days ago, clear data
        prefs.remove('water_$dayKey');
        prefs.setString('water_target_date_$dayKey', targetDateStr);
        stateMap[dayKey] = List.filled(bottlesCount, false);
      } else {
        final keys = prefs.getStringList('water_$dayKey');
        if (keys != null && keys.length == bottlesCount) {
          stateMap[dayKey] = keys.map((e) => e == 'true').toList();
        } else {
          stateMap[dayKey] = List.filled(bottlesCount, false);
        }
      }
    }

    return stateMap;
  }

  void toggleBottle(String dayKey, int index) {
    if (!state.containsKey(dayKey)) return;
    final newStateMap = Map<String, List<bool>>.from(state);
    final dayList = List<bool>.from(newStateMap[dayKey]!);
    dayList[index] = !dayList[index];
    newStateMap[dayKey] = dayList;
    state = newStateMap;
    
    SharedPrefsLogic.instance.setStringList('water_$dayKey', dayList.map((e) => e.toString()).toList());

    final now = DateTime.now().subtract(const Duration(hours: 2));
    final List<String> dayKeys = [DailyPlanData.mon, DailyPlanData.tue, DailyPlanData.wed, DailyPlanData.thu, DailyPlanData.fri, DailyPlanData.sat, DailyPlanData.sun];
    final todayKey = dayKeys[now.weekday - 1];
    if (dayKey == todayKey) {
      NotificationService().syncWaterReminders(todayWaterState: dayList);
    }
  }
}

final waterTrackerProvider = NotifierProvider<WaterTrackerNotifier, Map<String, List<bool>>>(WaterTrackerNotifier.new);

class ReminderTrackerNotifier extends Notifier<Map<String, List<bool>>> {
  @override
  Map<String, List<bool>> build() {
    final prefs = SharedPrefsLogic.instance;
    final Map<String, List<bool>> stateMap = {};

    final now = DateTime.now().subtract(const Duration(hours: 2));
    final currentWeekday = now.weekday;

    final List<String> dayKeys = [DailyPlanData.mon, DailyPlanData.tue, DailyPlanData.wed, DailyPlanData.thu, DailyPlanData.fri, DailyPlanData.sat, DailyPlanData.sun];

    for (int i = 0; i < 7; i++) {
      final dayKey = dayKeys[i];
      final tabWeekday = i + 1; // 1 to 7

      DateTime targetDate;
      final differenceInDays = tabWeekday <= currentWeekday
          ? (currentWeekday - tabWeekday)
          : (7 - (tabWeekday - currentWeekday));

      if (tabWeekday <= currentWeekday) {
        targetDate = now.subtract(Duration(days: currentWeekday - tabWeekday));
      } else {
        targetDate = now.subtract(Duration(days: 7 - (tabWeekday - currentWeekday)));
      }

      final targetDateStr = '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';
      
      final savedTargetDateStr = prefs.getString('reminders_target_date_$dayKey');
      final remindersCount = DailyPlanData.getReminders(dayKey).length;
      
      if (savedTargetDateStr != targetDateStr || differenceInDays > 5) {
        prefs.remove('reminders_$dayKey');
        prefs.setString('reminders_target_date_$dayKey', targetDateStr);
        stateMap[dayKey] = List.filled(remindersCount, false);
      } else {
        final keys = prefs.getStringList('reminders_$dayKey');
        if (keys != null && keys.length == remindersCount) {
          stateMap[dayKey] = keys.map((e) => e == 'true').toList();
        } else {
          stateMap[dayKey] = List.filled(remindersCount, false);
        }
      }
    }

    return stateMap;
  }

  void toggleReminder(String dayKey, int index) {
    if (!state.containsKey(dayKey)) return;
    final newStateMap = Map<String, List<bool>>.from(state);
    final dayList = List<bool>.from(newStateMap[dayKey]!);
    dayList[index] = !dayList[index];
    newStateMap[dayKey] = dayList;
    state = newStateMap;
    
    SharedPrefsLogic.instance.setStringList('reminders_$dayKey', dayList.map((e) => e.toString()).toList());
  }
}

final reminderTrackerProvider = NotifierProvider<ReminderTrackerNotifier, Map<String, List<bool>>>(ReminderTrackerNotifier.new);

// --- UI ---
class DailyPlanScreen extends ConsumerStatefulWidget {
  const DailyPlanScreen({super.key});

  @override
  ConsumerState<DailyPlanScreen> createState() => _DailyPlanScreenState();
}

class _DailyPlanScreenState extends ConsumerState<DailyPlanScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  final List<String> days = [DailyPlanData.mon, DailyPlanData.tue, DailyPlanData.wed, DailyPlanData.thu, DailyPlanData.fri, DailyPlanData.sat, DailyPlanData.sun, 'nutrition'];
  final List<String> displayDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', 'Nutrition'];
  final Map<String, GlobalKey> _itemKeys = {};
  
  bool _showWater = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService().requestPermissions();
    NotificationService().syncWaterReminders();
    _tabController = TabController(length: 8, vsync: this);
    // Set to current day (0 = monday in our tab layout, but DateTime.weekday is 1=Mon, 7=Sun)
    int currentDayIndex = DateTime.now().weekday - 1; 
    _tabController.index = currentDayIndex;

    _tabController.addListener(() {
      setState(() {});
      if (!_tabController.indexIsChanging) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrentTime());
      }
    });
    
    // Scroll immediately after first frame render
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrentTime());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotificationService().syncWaterReminders();
    }
  }

  void _showReasoningDialog() async {
    try {
      final content = await rootBundle.loadString('docs/reasoning.txt');
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.info_outline, color: Colors.blueAccent),
              SizedBox(width: 8),
              Text('Supplement Info & Conflicts', style: TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                content,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace', color: Colors.white70),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading reasoning file: $e')),
      );
    }
  }

  void _scrollToCurrentTime() {
    if (!mounted) return;
    int dayIndex = _tabController.index;
    if (dayIndex >= 7) return; // nutrition
    
    String currentDayKey = days[dayIndex];
    if (DateTime.now().weekday - 1 != dayIndex) return; // Only scroll if viewing today
    
    final items = DailyPlanData.schedules[currentDayKey] ?? [];
    
    int targetIndex = -1;
    final now = DateTime.now();
    final currentMins = now.hour * 60 + now.minute;
    
    for (int i = 0; i < items.length; i++) {
       final startMins = _parseStartTimeMins(items[i].time);
       if (startMins != null && currentMins >= startMins) {
           targetIndex = i;
       }
    }
    
    if (targetIndex != -1) {
       final key = _itemKeys['${currentDayKey}_$targetIndex'];
        if (key != null && key.currentContext != null) {
          Scrollable.ensureVisible(
            key.currentContext!,
            duration: Duration.zero,
            alignment: 0.0, // exactly at the top edge
          );
        }
    }
  }

  int? _parseStartTimeMins(String timeString) {
    try {
      final parts = timeString.split('-');
      if (parts.length != 2) return null;
      
      final startStr = parts[0].trim();
      final endPart = parts[1].trim();
      
      final endTokens = endPart.split(' ');
      if (endTokens.length != 2) return null;
      
      final endStr = endTokens[0];
      final amPm = endTokens[1].toLowerCase();
      
      int parseTime(String timeStr, bool isPm) {
        final tParts = timeStr.split(':');
        int h = int.parse(tParts[0]);
        int m = int.parse(tParts[1]);
        if (isPm && h != 12) h += 12;
        if (!isPm && h == 12) h = 0;
        return h * 60 + m;
      }
      
      bool startIsPm = amPm == 'pm';
      int startH = int.parse(startStr.split(':')[0]);
      int endH = int.parse(endStr.split(':')[0]);
      
      if (amPm == 'pm') {
        if (startH == 12) {
           startIsPm = true;
        } else if (endH == 12 && startH >= 7 && startH < 12) {
           startIsPm = false; // e.g. "9:00-12:00 pm" -> 9 AM
        } else if (startH > endH && endH != 12) {
           startIsPm = false; // e.g. "10:00-1:00 pm" -> 10 AM
        } else {
           startIsPm = true; // e.g. "10:15-10:45 pm" -> 10 PM
        }
      }
      
      return parseTime(startStr, startIsPm);
    } catch (e) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        leadingWidth: 90,
        leading: Center(
          child: _buildToggleButton('Water', _showWater, Colors.blueAccent, () {
            setState(() { _showWater = !_showWater; });
          }),
        ),
        title: const Text('Daily Plan'),
        actions: [
          if (_tabController.index < 7)
            _buildTrackableStatsButton(days[_tabController.index]),
          const SizedBox(width: 8),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: false,
          labelPadding: EdgeInsets.zero,
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
          tabs: displayDays.map((d) {
            if (d == 'Nutrition') {
              return Tab(
                child: GestureDetector(
                  onLongPress: _showReasoningDialog,
                  child: Text(d),
                ),
              );
            }
            return Tab(text: d);
          }).toList(),
        ),
      ),
      body: TweenAnimationBuilder<double>(
        duration: const Duration(milliseconds: 300),
        tween: Tween(begin: 0.0, end: 1.0),
        builder: (context, value, child) {
          return Opacity(
            opacity: value,
            child: child,
          );
        },
        child: TabBarView(
          controller: _tabController,
          children: days.map((day) => day == 'nutrition' ? _buildNutritionTab() : _buildDayContent(day)).toList(),
        ),
      ),
    );
  }

  bool _isTimePassed(String dayKey, String timeString) {
    final int currentWeekday = DateTime.now().weekday; // 1 (Mon) to 7 (Sun)
    final int tabWeekday = days.indexOf(dayKey) + 1; // 1 to 7
    
    // The days in the tab layout always refer to today or a past day in the rolling 7-day window.
    if (tabWeekday != currentWeekday) {
       return true;
    }

    final startMins = _parseStartTimeMins(timeString);
    if (startMins == null) return false;
    final now = DateTime.now();
    final currentMins = now.hour * 60 + now.minute;
    return currentMins >= startMins;
  }

  Widget _buildTrackableStatsButton(String dayKey) {
    int total = 0;
    int completed = 0;
    
    final items = DailyPlanData.schedules[dayKey] ?? [];
    final strikeState = ref.watch(detailStrikethroughProvider);
    final dayStrikes = strikeState[dayKey] ?? {};

    for (int i = 0; i < items.length; i++) {
      for (int j = 0; j < items[i].details.length; j++) {
        if (items[i].details[j].isTrackable) {
          total++;
          if (dayStrikes.contains(i * 100 + j)) {
            completed++;
          }
        }
      }
    }

    if (total == 0) return const SizedBox.shrink();

    return Center(
      child: GestureDetector(
        onTap: () => _showTrackableDetailsDialog(dayKey),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.blueAccent.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.blueAccent,
              width: 1.5,
            ),
          ),
          child: Text(
            '$completed / $total',
            style: const TextStyle(
              color: Colors.blueAccent,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  void _showTrackableDetailsDialog(String dayKey) {
    final items = DailyPlanData.schedules[dayKey] ?? [];
    final strikeState = ref.read(detailStrikethroughProvider);
    final dayStrikes = strikeState[dayKey] ?? {};

    List<String> completedList = [];
    List<Map<String, dynamic>> leftoverList = []; 

    for (int i = 0; i < items.length; i++) {
      for (int j = 0; j < items[i].details.length; j++) {
        if (items[i].details[j].isTrackable) {
          final text = items[i].details[j].text;
          if (dayStrikes.contains(i * 100 + j)) {
            completedList.add(text);
          } else {
            final isRed = _isTimePassed(dayKey, items[i].time);
            leftoverList.add({ 'text': text, 'isRed': isRed });
          }
        }
      }
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Trackable Items', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
              const SizedBox(height: 16),
              if (leftoverList.isNotEmpty) ...[
                const Text('Leftovers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.orangeAccent)),
                const SizedBox(height: 8),
                ...leftoverList.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• ${item['text']}', style: TextStyle(color: item['isRed'] ? Colors.redAccent : Colors.white70)),
                )),
                const SizedBox(height: 16),
              ],
              if (completedList.isNotEmpty) ...[
                const Text('Completed', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.greenAccent)),
                const SizedBox(height: 8),
                ...completedList.map((text) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $text', style: TextStyle(color: Colors.grey.withValues(alpha: 0.5), decoration: TextDecoration.lineThrough)),
                )),
              ],
              if (completedList.isEmpty && leftoverList.isEmpty)
                const Text('No trackable items for this day.', style: TextStyle(color: Colors.grey)),
            ],
          ),
        );
      }
    );
  }

  Widget _buildToggleButton(String label, bool isActive, Color activeColor, VoidCallback onTap) {
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: isActive ? activeColor.withValues(alpha: 0.2) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isActive ? activeColor : Colors.grey.withValues(alpha: 0.5),
              width: 1.5,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: isActive ? activeColor : Colors.grey,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReminderItem(String dayKey, int index, String text, bool isChecked) {
    return GestureDetector(
      onTap: () => ref.read(reminderTrackerProvider.notifier).toggleReminder(dayKey, index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isChecked ? Colors.green.withValues(alpha: 0.1) : Colors.amber.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isChecked ? Colors.green.withValues(alpha: 0.5) : Colors.amberAccent, 
            width: 1.5
          ),
          boxShadow: isChecked ? null : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            )
          ],
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isChecked ? Colors.green.withValues(alpha: 0.2) : Colors.transparent,
                border: Border.all(color: isChecked ? Colors.greenAccent : Colors.amberAccent.withValues(alpha: 0.5), width: 2),
              ),
              child: Center(
                child: isChecked ? const Icon(Icons.check, size: 14, color: Colors.greenAccent) : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: isChecked ? Colors.grey : Colors.amberAccent,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  decoration: isChecked ? TextDecoration.lineThrough : null,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyReminders(String dayKey) {
    final reminders = DailyPlanData.getReminders(dayKey);
    if (reminders.isEmpty) return const SizedBox.shrink();

    final reminderStateMap = ref.watch(reminderTrackerProvider);
    final reminderState = reminderStateMap[dayKey] ?? [];

    final completedReminders = <MapEntry<int, String>>[];
    for (int i = 0; i < reminders.length; i++) {
      final isChecked = i < reminderState.length ? reminderState[i] : false;
      if (isChecked) {
        completedReminders.add(MapEntry(i, reminders[i]));
      }
    }

    if (completedReminders.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: completedReminders.map((entry) {
          return _buildReminderItem(dayKey, entry.key, entry.value, true);
        }).toList(),
      ),
    );
  }

  Widget _buildDayContent(String dayKey) {
    final items = DailyPlanData.schedules[dayKey] ?? [];
    
    NutritionFact dailyTotals = const NutritionFact();
    for (var item in items) {
      if (item.mealRecord != null) {
        dailyTotals += item.mealRecord!.totalNutrition;
      }
    }

    final reminders = DailyPlanData.getReminders(dayKey);
    final reminderStateMap = ref.watch(reminderTrackerProvider);
    final reminderState = reminderStateMap[dayKey] ?? [];

    final incompleteReminders = <MapEntry<int, String>>[];
    for (int i = 0; i < reminders.length; i++) {
      final isChecked = i < reminderState.length ? reminderState[i] : false;
      if (!isChecked) {
        incompleteReminders.add(MapEntry(i, reminders[i]));
      }
    }

    int totalTrackable = 0;
    int completedTrackable = 0;
    final strikeState = ref.watch(detailStrikethroughProvider);
    final dayStrikes = strikeState[dayKey] ?? {};

    for (int i = 0; i < items.length; i++) {
      for (int j = 0; j < items[i].details.length; j++) {
        if (items[i].details[j].isTrackable) {
          totalTrackable++;
          if (dayStrikes.contains(i * 100 + j)) {
            completedTrackable++;
          }
        }
      }
    }

    double stickyHeight = 0;

    if (_showWater) stickyHeight += 165.0;
    if (incompleteReminders.isNotEmpty) {
      stickyHeight += 16.0 + (incompleteReminders.length * 68.0);
    }
    
    return CustomScrollView(
      slivers: [
        if (stickyHeight > 0)
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyHeaderDelegate(
              extent: stickyHeight,
              child: Container(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_showWater)
                      Container(
                        height: 165.0,
                        padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 8),
                        child: _buildWaterTracker(dayKey),
                      ),
                    if (incompleteReminders.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.only(left: 16, right: 16, top: 8, bottom: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: incompleteReminders.map((entry) {
                            return SizedBox(
                              height: 68.0,
                              child: _buildReminderItem(dayKey, entry.key, entry.value, false),
                            );
                          }).toList(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                _buildDailyReminders(dayKey),
                if (DailyPlanData.isDeloadWeek()) ...[
                  _buildDeloadAlert(),
                  const SizedBox(height: 12),
                ],
                if (DailyPlanData.shouldScaleUpCardio()) ...[
                  _buildCardioScaleUpAlert(),
                  const SizedBox(height: 12),
                ],
                if (DailyPlanData.isBloodDonationWeek()) ...[
                  _buildBloodDonationAlert(),
                  const SizedBox(height: 12),
                ],

                const SizedBox(height: 16),
                ...items.asMap().entries.map((entry) {
                  int idx = entry.key;
                  TimelineItem item = entry.value;
                  String keyStr = '${dayKey}_$idx';
                  _itemKeys[keyStr] ??= GlobalKey();
                  
                  return _buildTimelineItem(item, _itemKeys[keyStr]!, dayKey, idx);
                }),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNutritionTab() {
    NutritionFact weeklyTotals = const NutritionFact();
    final Map<String, NutritionFact> dailyTotalsMap = {};
    
    for (int i = 0; i < 7; i++) {
      final dayKey = days[i];
      final dayItems = DailyPlanData.schedules[dayKey] ?? [];
      NutritionFact dayTotal = const NutritionFact();
      
      for (var item in dayItems) {
        if (item.mealRecord != null) {
          dayTotal += item.mealRecord!.totalNutrition;
          weeklyTotals += item.mealRecord!.totalNutrition;
        }
      }
      dailyTotalsMap[dayKey] = dayTotal;
    }
    
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Daily Summaries', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.copy, color: Colors.white),
                  tooltip: 'Copy JSON for AI',
                  onPressed: () {
                    final exportData = {
                      'weeklyTotals': weeklyTotals.toJson(),
                      'dailyTotals': dailyTotalsMap.map((k, v) => MapEntry(k, v.toJson())),
                    };
                    Clipboard.setData(ClipboardData(text: jsonEncode(exportData)));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Nutrition JSON copied to clipboard')),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.receipt_long, color: Colors.white),
                  tooltip: 'Copy Detailed JSON',
                  onPressed: () {
                    final Map<String, dynamic> detailedExport = {};
                    for (int i = 0; i < 7; i++) {
                      final dayKey = days[i];
                      final dayItems = DailyPlanData.schedules[dayKey] ?? [];
                      final Map<String, dynamic> timePeriods = {};
                      
                      for (var item in dayItems) {
                        if (item.mealRecord != null) {
                          final nutrition = item.mealRecord!.totalNutrition;
                          if (nutrition.calories > 0 || nutrition.protein > 0 || nutrition.carbs > 0 || nutrition.fat > 0 || nutrition.microNutrients.isNotEmpty) {
                            timePeriods[item.time] = {
                              'title': item.title,
                              'nutrition': nutrition.toJson(),
                            };
                          }
                        }
                      }
                      detailedExport[dayKey] = timePeriods;
                    }
                    Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('    ').convert(detailedExport)));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Detailed Nutrition JSON copied to clipboard')),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (int i = 0; i < 7; i++) 
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: ExpansionTile(
              title: Text('${displayDays[i]} Nutrition', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
              collapsedBackgroundColor: Theme.of(context).cardColor,
              backgroundColor: Theme.of(context).cardColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              children: [
                _buildDailyNutritionSummary(dailyTotalsMap[days[i]]!, title: ''),
              ],
            ),
          ),
        const SizedBox(height: 16),
        const Text('Overall', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
        const SizedBox(height: 16),
        ExpansionTile(
          title: const Text('Weekly Summary', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          initiallyExpanded: true,
          collapsedBackgroundColor: Theme.of(context).cardColor,
          backgroundColor: Theme.of(context).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          children: [
            _buildDailyNutritionSummary(weeklyTotals, title: ''),
          ],
        ),
      ],
    );
  }


  Widget _buildDailyNutritionSummary(NutritionFact total, {String title = 'Daily Nutrition Goal'}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildMacroCircle('Calories', '${total.calories.round()}', Colors.orangeAccent),
              _buildMacroCircle('Protein', '${total.protein.round()}g', Colors.blueAccent),
              _buildMacroCircle('Carbs', '${total.carbs.round()}g', Colors.greenAccent),
              _buildMacroCircle('Fat', '${total.fat.round()}g', Colors.purpleAccent),
            ],
          ),
          if (total.microNutrients.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Micronutrients & Supplements', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white70)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: total.microNutrients.entries.map((e) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.tealAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.tealAccent.withValues(alpha: 0.4)),
                ),
                child: Text('${e.key}: ${_formatMicronutrient(e.value)}', style: const TextStyle(fontSize: 12, color: Colors.tealAccent, fontWeight: FontWeight.w600)),
              )).toList(),
            ),
          ],
        ],
      ),
    );
  }

  String _formatMicronutrient(double value) {
    if (value == value.toInt()) return value.toInt().toString();
    return value.toStringAsFixed(1);
  }

  Widget _buildMacroCircle(String label, String value, Color color) {
    return Column(
      children: [
        Container(
          width: 65,
          height: 65,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color.withOpacity(0.5), width: 3),
            color: color.withOpacity(0.1),
          ),
          child: Center(
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: color),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(fontSize: 13, color: Colors.white70, fontWeight: FontWeight.w500)),
      ],
    );
  }

  Widget _buildWaterTracker(String dayKey) {
    final waterStateMap = ref.watch(waterTrackerProvider);
    final waterState = waterStateMap[dayKey] ?? [];
    final bottlesCount = DailyPlanData.waterBottles[dayKey] ?? 0;
    final totalOz = bottlesCount * 21;

    int? currentIndex;
    bool isRed = false;

    final now = DateTime.now();
    // Monday is 1, Sunday is 7 in DateTime.weekday
    final dayIndex = days.indexOf(dayKey) + 1;
    
    if (now.weekday == dayIndex && bottlesCount > 0) {
      final wakeMinutes = 7 * 60; // 7:00 AM
      final stopDrinkingMinutes = 20 * 60; // 8:00 PM
      final currentMinutes = now.hour * 60 + now.minute;

      if (currentMinutes < wakeMinutes) {
        currentIndex = 0;
      } else if (currentMinutes < stopDrinkingMinutes) {
        final windowLength = stopDrinkingMinutes - wakeMinutes; // 810 mins
        final minutesPerBottle = windowLength / bottlesCount;
        final elapsed = currentMinutes - wakeMinutes;
        currentIndex = (elapsed / minutesPerBottle).floor();
        if (currentIndex! >= bottlesCount) currentIndex = bottlesCount - 1;
      } else {
        currentIndex = bottlesCount - 1;
        isRed = true;
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daily Water Intake',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '1 bottle = 21oz. Total: ${totalOz}oz',
                    style: const TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                ],
              ),
              Builder(
                builder: (context) {
                  final remindersEnabled = SharedPrefsLogic.instance.getBool('water_reminders_enabled') ?? true;
                  return IconButton(
                    icon: Icon(
                      remindersEnabled ? Icons.notifications_active : Icons.notifications_off_outlined,
                      color: remindersEnabled ? Colors.amber : Colors.grey,
                      size: 22,
                    ),
                    tooltip: remindersEnabled ? 'Water reminders active (every 8m)' : 'Water reminders off',
                    onPressed: () async {
                      final nextVal = !remindersEnabled;
                      await SharedPrefsLogic.instance.setBool('water_reminders_enabled', nextVal);
                      if (nextVal) {
                        await NotificationService().requestPermissions();
                        await NotificationService().syncWaterReminders(isEnabled: true);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Water reminders enabled (every 8 min when due)'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      } else {
                        await NotificationService().cancelWaterReminders();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Water reminders disabled'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      }
                      setState(() {});
                    },
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(
              bottlesCount,
              (index) {
                final isChecked = waterState[index];
                
                Color borderColor;
                Color bgColor;
                Color iconColor;
                
                if (index == currentIndex) {
                  if (isRed) {
                    borderColor = Colors.redAccent;
                    bgColor = isChecked ? Colors.red.withValues(alpha: 0.2) : Colors.transparent;
                    iconColor = isChecked ? Colors.redAccent : Colors.redAccent.withValues(alpha: 0.5);
                  } else {
                    borderColor = Colors.amber;
                    bgColor = isChecked ? Colors.amber.withValues(alpha: 0.2) : Colors.transparent;
                    iconColor = isChecked ? Colors.amber : Colors.amber.withValues(alpha: 0.5);
                  }
                } else {
                  borderColor = isChecked ? Colors.blueAccent : Colors.grey.withValues(alpha: 0.5);
                  bgColor = isChecked ? Colors.blue.withValues(alpha: 0.2) : Colors.transparent;
                  iconColor = isChecked ? Colors.blueAccent : Colors.grey.withValues(alpha: 0.5);
                }

                return GestureDetector(
                  onTap: () => ref.read(waterTrackerProvider.notifier).toggleBottle(dayKey, index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: bgColor,
                      border: Border.all(
                        color: borderColor,
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.water_drop,
                        size: 20,
                        color: iconColor,
                      ),
                    ),
                  ),
                );
              },
            ),
          )
        ],
      ),
    );
  }

  Widget _buildTimelineItem(TimelineItem item, GlobalKey key, String dayKey, int itemIndex) {
    Widget _buildHighlightedText(String text, TextStyle baseStyle) {
      final words = <String>[];
      
      if (words.isEmpty) {
        return Text(text, style: baseStyle);
      }
      
      final RegExp highlightRegex = RegExp('(${words.join('|')})', caseSensitive: false);
      final spans = <InlineSpan>[];
      text.splitMapJoin(
        highlightRegex,
        onMatch: (m) {
          spans.add(TextSpan(
            text: m.group(0),
            style: baseStyle.copyWith(color: Colors.redAccent, fontWeight: FontWeight.bold),
          ));
          return '';
        },
        onNonMatch: (m) {
          spans.add(TextSpan(text: m));
          return '';
        },
      );
      return Text.rich(TextSpan(style: baseStyle, children: spans));
    }

    return Padding(
      key: key,
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Icon Column
          Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).cardColor,
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Center(child: Text(item.icon, style: const TextStyle(fontSize: 20))),
              ),
              // We could add a little line here for a true timeline aesthetic if we aren't the last item
            ],
          ),
          const SizedBox(width: 16),
          // Content Column
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.time, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueAccent)),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: _buildHighlightedText(
                              item.title,
                              const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                            ),
                          ),
                          if (item.isCardio && DailyPlanData.shouldScaleUpCardio()) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.orangeAccent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.orangeAccent, width: 1),
                              ),
                              child: const Text(
                                'SCALE-UP (+10 min)',
                                style: TextStyle(
                                  color: Colors.orangeAccent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (item.mealRecord != null && item.mealRecord!.totalNutrition.calories > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.orangeAccent.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.orangeAccent.withOpacity(0.4)),
                        ),
                        child: Text(
                          '${item.mealRecord!.totalNutrition.calories.round()} kcal',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.orangeAccent),
                        ),
                      ),
                  ],
                ),
                if (item.details.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildDetailsList(item, dayKey, itemIndex),
                ],
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildDetailsList(TimelineItem item, String dayKey, int itemIndex) {
    final strikeState = ref.watch(detailStrikethroughProvider);
    final dayStrikes = strikeState[dayKey] ?? {};
    final isLargeText = item.title.startsWith('Shower & Bed Prep') || item.title.startsWith('Night Supplement');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: item.details.asMap().entries.map((entry) {
          final detailIndex = entry.key;
          final detail = entry.value;
          final compositeIndex = itemIndex * 100 + detailIndex;
          final isStruck = detail.isTrackable && dayStrikes.contains(compositeIndex);
          final showRed = !isStruck && detail.isTrackable && _isTimePassed(dayKey, item.time);

          Widget content = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('• ', style: TextStyle(
                color: isStruck ? Colors.grey.withValues(alpha: 0.4) : (showRed ? Colors.redAccent : Colors.grey),
                fontSize: isLargeText ? 18 : null,
              )),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: TextStyle(
                    color: isStruck ? Colors.grey.withValues(alpha: 0.35) : (showRed ? Colors.redAccent : Colors.white70),
                    fontSize: isLargeText ? 18 : null,
                    height: isLargeText ? 1.4 : null,
                    decoration: isStruck ? TextDecoration.lineThrough : null,
                    decorationColor: Colors.grey.withValues(alpha: 0.6),
                    decorationThickness: 2,
                  ),
                  child: Text(detail.text),
                ),
              ),
            ],
          );

          if (!detail.isTrackable) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: content,
            );
          }

          return GestureDetector(
            onTap: () => ref.read(detailStrikethroughProvider.notifier).toggleDetail(dayKey, compositeIndex),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: content,
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCardioScaleUpAlert() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orangeAccent, width: 2),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.directions_run, color: Colors.orangeAccent, size: 20),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Beginning this week, add 10 min to each session of your cardio.',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeloadAlert() {
    return GestureDetector(
      onTap: () => _showDeloadDialog(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent, width: 2),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.warning_rounded, color: Colors.redAccent, size: 22),
            SizedBox(width: 8),
            Text(
              'DELOAD WEEK',
              style: TextStyle(
                color: Colors.redAccent,
                fontSize: 16,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            SizedBox(width: 8),
            Text('Tap for details', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  void _showDeloadDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.fitness_center, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Deload Protocol', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Text(
            DailyPlanData.deloadProtocolText, // single source of truth (daily_plan_data.dart)
            style: TextStyle(height: 1.5, fontSize: 14),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it — heavy weight, low volume! 🧠'),
          ),
        ],
      ),
    );
  }


  Widget _buildBloodDonationAlert() {
    return GestureDetector(
      onTap: () {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('🩸 Therapeutic Phlebotomy Protocol', style: TextStyle(fontWeight: FontWeight.bold)),
            content: const Text(
              'Therapeutic Phlebotomy Check: It has been ~5 months. To manage high ferritin buildup from a continuous, high-heme red meat diet, therapeutic phlebotomy may be required to clear oxidative stress and generate fresh erythrocytes.\n\nACTION REQUIRED: Order a full iron panel. Only execute donation if Serum Ferritin is > 250 ng/mL. Do not rely only on the hemoglobin screening being over 13.3g/dL.',
              style: TextStyle(height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Got it! 🩸'),
              ),
            ],
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.redAccent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.redAccent, width: 2),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.bloodtype, color: Colors.redAccent, size: 22),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                '🩸 DONATE BLOOD THIS WEEK',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }


}

class _StickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double extent;

  _StickyHeaderDelegate({required this.child, required this.extent});

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return child;
  }

  @override
  bool shouldRebuild(covariant _StickyHeaderDelegate oldDelegate) {
    return true;
  }
}
