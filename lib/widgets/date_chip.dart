import 'package:flutter/material.dart';

import '../core/utils/formatters.dart';
import '../data/filters.dart';
import '../theme/app_theme.dart';
import 'menu_chip.dart';

/// RE's "Last 30 days ▾" button for visit dates, with a dropdown calendar
/// for exact days (like the old app's start/end pickers): quick picks on
/// the left, From / To and a month calendar with FCL week numbers on the
/// right. Shared state (Filters), so the dates carry across visit pages.
class DateChip extends StatefulWidget {
  const DateChip({super.key});

  @override
  State<DateChip> createState() => _DateChipState();
}

class _DateChipState extends State<DateChip> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Filters.instance,
      builder: (context, _) => MenuAnchor(
        controller: _menu,
        alignmentOffset: const Offset(0, 6),
        style: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(AppColors.white),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(10),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.line),
          )),
        ),
        // A whole panel as the "menu". Its own buttons don't close it (only
        // Apply, Cancel, a quick pick or a click outside do), so picking
        // two days is two clicks without the dropdown vanishing.
        menuChildren: [
          DateRangePanel(
            onDone: _menu.close,
            initial: Filters.instance.visitRange(),
            onApply: Filters.instance.setCustomRange,
            presets: true,
          ),
        ],
        builder: (context, controller, _) => Tooltip(
          message: 'Visit dates',
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => controller.isOpen ? controller.close() : controller.open(),
            child: ChipFace(
              icon: Icons.calendar_today_outlined,
              label: Filters.instance.dateLabel,
            ),
          ),
        ),
      ),
    );
  }
}

/// The calendar panel: From/To boxes, a Monday-first month grid with FCL
/// week numbers, Apply / Cancel. Public since step 4a so the Overview's
/// "Custom" button opens the same calendar as the Visits page.
///
/// [presets] adds the Visits page's QUICK PICK column (it sets the list
/// pages' Filters, so only the Visits date chip uses it; the Overview has
/// its own pills for that).
class DateRangePanel extends StatefulWidget {
  const DateRangePanel({
    super.key,
    required this.onDone,
    required this.onApply,
    this.initial,
    this.presets = false,
  });

  /// Closes the dropdown (Cancel, Apply or a quick pick).
  final VoidCallback onDone;

  /// The chosen days, both included.
  final void Function(DateTime from, DateTime to) onApply;

  /// Shown when it opens (end exclusive, as everywhere). Null: nothing.
  final DayRange? initial;

  final bool presets;

  @override
  State<DateRangePanel> createState() => _DateRangePanelState();
}

class _DateRangePanelState extends State<DateRangePanel> {
  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// The old app started in 2023: nothing to show before that.
  static final _earliest = DateTime(2023, 1, 1);

  late final DateTime _today;
  DateTime? _from;
  DateTime? _to;

  /// The 1st of the month on screen.
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    // Open on whatever range is chosen now, so the calendar shows it.
    final r = widget.initial;
    if (r != null) {
      _from = r.start;
      final last = r.end.subtract(const Duration(days: 1));
      // "This month" runs to tomorrow internally; show today as the end.
      _to = last.isAfter(_today) ? _today : last;
    }
    final shown = _to ?? _today;
    _month = DateTime(shown.year, shown.month, 1);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
  String _fmt(DateTime? d) => d == null ? 'Pick a day' : '${d.day} ${_mon[d.month - 1]} ${d.year}';

  /// First click = start; second = end (if before the start, it becomes
  /// the new start instead); a third starts over.
  void _tapDay(DateTime d) {
    setState(() {
      if (_from == null || _to != null) {
        _from = d;
        _to = null;
      } else if (d.isBefore(_from!)) {
        _from = d;
      } else {
        _to = d;
      }
    });
  }

  /// A week number picks that whole FCL week, Monday to Sunday (a Sunday
  /// visit counts in its week, as on the phone). Clipped at today.
  void _tapWeek(DateTime monday) {
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    setState(() {
      _from = monday;
      _to = sunday.isAfter(_today) ? _today : sunday;
    });
  }

  void _apply() {
    if (_from == null) return;
    widget.onApply(_from!, _to ?? _from!);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    // IntrinsicHeight lets the divider run the full height of whichever
    // side is taller (a month can need 5 or 6 week rows).
    return IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.presets) ...[
            _presets(),
            const VerticalDivider(width: 1),
          ],
          SizedBox(width: 370, child: _calendar()),
        ],
      ),
    );
  }

  Widget _presets() {
    final current = Filters.instance.datePreset;
    return SizedBox(
      width: 170,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('QUICK PICK', style: AppText.eyebrow.copyWith(fontSize: 11)),
            ),
            for (final p in DatePreset.values)
              if (p != DatePreset.custom)
                InkWell(
                  // One click applies and closes: the common case is fast.
                  onTap: () {
                    Filters.instance.setDatePreset(p);
                    widget.onDone();
                  },
                  child: Container(
                    color: p == current ? AppColors.page : null,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    child: Text(p.label,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.inkSoft,
                          fontWeight: p == current ? FontWeight.w600 : FontWeight.w400,
                        )),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _calendar() {
    final canBack = _month.isAfter(_earliest);
    final canNext = _month.isBefore(DateTime(_today.year, _today.month, 1));

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _field('FROM', _from, active: _from == null || _to != null)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_forward, size: 16, color: AppColors.faint),
              ),
              Expanded(child: _field('TO', _to, active: _from != null && _to == null)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _navButton(Icons.chevron_left, canBack
                  ? () => setState(() => _month = DateTime(_month.year, _month.month - 1, 1))
                  : null),
              Expanded(
                child: Text('${_monthNames[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              _navButton(Icons.chevron_right, canNext
                  ? () => setState(() => _month = DateTime(_month.year, _month.month + 1, 1))
                  : null),
            ],
          ),
          const SizedBox(height: 8),
          _grid(),
          const SizedBox(height: 10),
          const Text(
            'Click a start day, then an end day. Click a week number for that whole week (Mon–Sun).',
            style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() {
                  _from = _today;
                  _to = _today;
                  _month = DateTime(_today.year, _today.month, 1);
                }),
                child: const Text('Today'),
              ),
              const Spacer(),
              OutlinedButton(onPressed: widget.onDone, child: const Text('Cancel')),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _from == null ? null : _apply,
                style: ElevatedButton.styleFrom(minimumSize: const Size(80, 40)),
                child: const Text('Apply'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(String label, DateTime? value, {required bool active}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        // The box the next click fills is outlined in red.
        border: Border.all(
          color: active ? AppColors.red : AppColors.inputBorder,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.eyebrow.copyWith(fontSize: 10.5, letterSpacing: 1.6)),
          const SizedBox(height: 2),
          Text(_fmt(value),
              style: TextStyle(fontSize: 14.5, color: value == null ? AppColors.faint : AppColors.ink)),
        ],
      ),
    );
  }

  Widget _navButton(IconData icon, VoidCallback? onTap) {
    return SizedBox(
      width: 32,
      height: 32,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(32, 32),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Icon(icon, size: 18),
      ),
    );
  }

  Widget _grid() {
    const heads = ['WK', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    // Weeks start on Monday, like FCL weeks; the grid begins on the
    // Monday on or before the 1st and runs until the month is covered.
    final firstMonday = DateTime(_month.year, _month.month, 1 - (_month.weekday - 1));
    final nextMonth = DateTime(_month.year, _month.month + 1, 1);

    final rows = <Widget>[];
    for (var monday = firstMonday;
        monday.isBefore(nextMonth);
        monday = DateTime(monday.year, monday.month, monday.day + 7)) {
      final weekStart = monday; // fixed for this row's callbacks
      rows.add(Row(
        children: [
          // The week number column: FCL's ISO weeks, the same numbers as
          // the phone's charts and the Monday meeting.
          SizedBox(
            width: 36,
            height: 34,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: weekStart.isAfter(_today) ? null : () => _tapWeek(weekStart),
              child: Tooltip(
                message: 'Week ${Formatters.isoWeek(weekStart)}',
                child: Center(
                  child: Text('${Formatters.isoWeek(weekStart)}',
                      style: const TextStyle(fontFamily: kMono, fontSize: 11.5, color: AppColors.faint)),
                ),
              ),
            ),
          ),
          for (var i = 0; i < 7; i++) _dayCell(DateTime(weekStart.year, weekStart.month, weekStart.day + i)),
        ],
      ));
    }

    return Column(
      children: [
        Row(
          children: [
            for (final (i, h) in heads.indexed)
              SizedBox(
                width: i == 0 ? 36 : 40,
                child: Text(h,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: kMono, fontSize: 10.5, letterSpacing: 1, color: AppColors.faint)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        ...rows,
      ],
    );
  }

  Widget _dayCell(DateTime d) {
    final day = _day(d);
    final future = day.isAfter(_today);
    final outside = day.month != _month.month;
    final isFrom = _from != null && day == _from;
    final isTo = _to != null && day == _to;
    final inRange = _from != null && _to != null && !day.isBefore(_from!) && !day.isAfter(_to!);
    final isToday = day == _today;

    Color text = AppColors.ink;
    if (outside) text = AppColors.faint;
    if (future) text = AppColors.line;
    if (isFrom || isTo) text = AppColors.white;

    return SizedBox(
      width: 40,
      height: 34,
      child: Container(
        // The pink band between the two chosen days.
        color: inRange ? AppColors.redTint : null,
        alignment: Alignment.center,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          // No visit can be dated in the future, so those days are off.
          onTap: future ? null : () => _tapDay(day),
          child: Container(
            width: 34,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // Brand red marks "your choice" here, not a status.
              color: (isFrom || isTo) ? AppColors.red : null,
              borderRadius: BorderRadius.circular(8),
              border: isToday && !(isFrom || isTo) ? Border.all(color: AppColors.ink, width: 1.5) : null,
            ),
            child: Text('${d.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  color: text,
                  fontWeight: (isFrom || isTo) ? FontWeight.w600 : FontWeight.w400,
                )),
          ),
        ),
      ),
    );
  }
}