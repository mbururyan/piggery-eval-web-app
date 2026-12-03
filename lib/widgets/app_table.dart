import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../utils/num_format.dart';
import '../utils/open_tab.dart';

/// One column of an [AppTable].
class TableColumn<T> {
  const TableColumn({
    required this.label,
    required this.width,
    required this.cell,
    this.sortKey,
    this.numeric = false,
    this.grow = false,
    this.sortable = false,
  });

  /// Header text. Shown in capitals, like RE's mono labels.
  final String label;
  final double width;

  /// What to draw in this column for one row.
  final Widget Function(T row) cell;

  /// What to sort by. Null = this column can't be sorted. Return a
  /// lowercase string for text so "achieng" and "Bett" sort A–Z.
  final Comparable<Object>? Function(T row)? sortKey;

  /// Numbers line up on the right.
  final bool numeric;

  /// Takes any spare width when the table is narrower than the screen.
  final bool grow;

  /// Clickable even without a [sortKey]: for tables where the PAGE does
  /// the sorting (see [AppTable.onHeaderTap]).
  final bool sortable;

  bool get canSort => sortKey != null || sortable;
}

/// The app's table: every row scrollable (only the visible ones are
/// drawn), a header that stays put, click a header to sort, a "#" column
/// like the phone's Excel exports. Built for thousands of rows.
///
/// Why not Flutter's DataTable: it builds every row up front, which
/// stutters in a browser at ~1,800 farmers. ListView.builder with a fixed
/// row height only builds what's on screen.
class AppTable<T> extends StatefulWidget {
  const AppTable({
    super.key,
    required this.columns,
    required this.rows,
    this.initialSort,
    this.initialAscending = true,
    this.emptyText = 'Nothing to show for these filters.',
    this.onHeaderTap,
    this.sortedColumn,
    this.sortAscending = true,
    this.rowLink,
    this.onRowTap,
  });

  final List<TableColumn<T>> columns;
  final List<T> rows;

  /// Index into [columns] to sort by at first.
  final int? initialSort;
  final bool initialAscending;
  final String emptyText;

  /// Set this when the PAGE sorts the rows (e.g. Farmers' "Sort by"
  /// menu). The table then shows [rows] exactly as given, reports header
  /// clicks here, and draws the arrow on [sortedColumn]. Left null, the
  /// table sorts by itself with each column's [TableColumn.sortKey].
  final ValueChanged<int>? onHeaderTap;
  final int? sortedColumn;
  final bool sortAscending;

  bool get _pageSorts => onHeaderTap != null;

  /// The app address a row opens (e.g. "/farmers/abc123"). With it, rows
  /// are clickable like links: a click calls [onRowTap]; Ctrl+click,
  /// Cmd+click or a middle-click opens [rowLink] in a new browser tab.
  final String Function(T row)? rowLink;
  final void Function(T row)? onRowTap;

  static const rowHeight = 36.0;
  /// Room for a two-line heading ("FARMS / VISITED") instead of cutting
  /// it off with "…" (Ryan, 1 Dec).
  static const headerHeight = 52.0;
  static const _indexWidth = 64.0;

  /// The light lines between columns (Ryan, 3 Dec: "clearly separate the
  /// values"). Fainter than the row lines so the grid reads by row first.
  static const columnLine = BorderSide(color: Color(0xFFEFEAE3));

  @override
  State<AppTable<T>> createState() => _AppTableState<T>();
}

class _AppTableState<T> extends State<AppTable<T>> {
  late int? _sortCol = widget.initialSort;
  late bool _ascending = widget.initialAscending;

  final _hScroll = ScrollController();
  final _vScroll = ScrollController();

  // The sorted rows, remembered so a hover or a scroll doesn't re-sort
  // 1,800 rows. Re-sorted only when the rows or the sort change.
  List<T>? _sorted;
  List<T>? _sortedFrom;
  (int?, bool)? _sortedBy;

  @override
  void dispose() {
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  List<T> get _rows {
    if (widget._pageSorts) return widget.rows;
    final by = (_sortCol, _ascending);
    if (_sorted != null && identical(_sortedFrom, widget.rows) && _sortedBy == by) {
      return _sorted!;
    }
    final list = List<T>.of(widget.rows);
    final key = _sortCol == null ? null : widget.columns[_sortCol!].sortKey;
    if (key != null) {
      list.sort((a, b) {
        final ka = key(a), kb = key(b);
        // Blanks always go to the bottom, whichever way you sort: you want
        // the real values first in both directions.
        if (ka == null && kb == null) return 0;
        if (ka == null) return 1;
        if (kb == null) return -1;
        final c = ka.compareTo(kb);
        return _ascending ? c : -c;
      });
    }
    _sorted = list;
    _sortedFrom = widget.rows;
    _sortedBy = by;
    return list;
  }

  void _tapHeader(int i) {
    if (!widget.columns[i].canSort) return;
    if (widget._pageSorts) {
      widget.onHeaderTap!(i);
      return;
    }
    setState(() {
      if (_sortCol == i) {
        _ascending = !_ascending;
      } else {
        _sortCol = i;
        // Numbers start biggest-first (top farms); text starts A–Z.
        _ascending = !widget.columns[i].numeric;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final cols = widget.columns;

    return LayoutBuilder(builder: (context, constraints) {
      // Fixed widths, with any spare screen width shared by the "grow"
      // columns, so a wide monitor doesn't leave a blank strip on the right.
      final natural = AppTable._indexWidth + cols.fold<double>(0, (s, c) => s + c.width);
      final spare = math.max(0.0, constraints.maxWidth - natural);
      final growers = cols.where((c) => c.grow).length;
      double widthOf(TableColumn<T> c) =>
          c.width + (c.grow && growers > 0 ? spare / growers : 0);
      final total = math.max(natural, constraints.maxWidth);

      return Scrollbar(
        controller: _hScroll,
        thumbVisibility: true,
        notificationPredicate: (n) => n.depth == 0,
        child: SingleChildScrollView(
          controller: _hScroll,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: total,
            child: Column(
              children: [
                _header(cols, widthOf),
                Expanded(
                  child: rows.isEmpty
                      ? Center(
                          child: Text(widget.emptyText, style: AppText.cardSubtitle),
                        )
                      : Scrollbar(
                          controller: _vScroll,
                          thumbVisibility: true,
                          child: ListView.builder(
                            controller: _vScroll,
                            itemCount: rows.length,
                            itemExtent: AppTable.rowHeight,
                            itemBuilder: (context, i) => _Row(
                                index: i,
                                onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(rows[i]),
                                link: widget.rowLink?.call(rows[i]),
                                cells: [
                                  for (final (j, c) in cols.indexed)
                                    _Cell(
                                      width: widthOf(c),
                                      numeric: c.numeric,
                                      last: j == cols.length - 1,
                                      child: c.cell(rows[i]),
                                    ),
                                ]),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _header(List<TableColumn<T>> cols, double Function(TableColumn<T>) widthOf) {
    return Container(
      height: AppTable.headerHeight,
      decoration: const BoxDecoration(
        color: AppColors.page,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: AppTable._indexWidth,
            height: double.infinity,
            alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(border: Border(right: AppTable.columnLine)),
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              child: Text('#', style: AppText.eyebrow.copyWith(fontSize: 11.5)),
            ),
          ),
          for (var i = 0; i < cols.length; i++)
            Container(
              width: widthOf(cols[i]),
              height: double.infinity,
              // No line after the last column: the card's edge is enough.
              decoration: i == cols.length - 1
                  ? null
                  : const BoxDecoration(border: Border(right: AppTable.columnLine)),
              child: _HeaderCell(
                label: cols[i].label,
                numeric: cols[i].numeric,
                sortable: cols[i].canSort,
                sortedAscending: widget._pageSorts
                    ? (widget.sortedColumn == i ? widget.sortAscending : null)
                    : (_sortCol == i ? _ascending : null),
                onTap: () => _tapHeader(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({
    required this.label,
    required this.numeric,
    required this.sortable,
    required this.sortedAscending,
    required this.onTap,
  });

  final String label;
  final bool numeric;
  final bool sortable;

  /// null = not the sorted column.
  final bool? sortedAscending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = sortedAscending != null;
    // Wraps onto a second line at a space; only a third line would be cut.
    final text = Text(
      label.toUpperCase(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: numeric ? TextAlign.right : TextAlign.left,
      style: AppText.eyebrow.copyWith(
        fontSize: 11.5,
        height: 1.25,
        letterSpacing: 1.0,
        color: active ? AppColors.ink : AppColors.muted,
      ),
    );
    final arrow = Icon(
      sortedAscending == false ? Icons.arrow_downward : Icons.arrow_upward,
      size: 14,
      color: active ? AppColors.red : Colors.transparent,
    );

    return InkWell(
      onTap: sortable ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisAlignment: numeric ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: numeric
              ? [arrow, const SizedBox(width: 4), Flexible(child: text)]
              : [Flexible(child: text), const SizedBox(width: 4), arrow],
        ),
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({required this.index, required this.cells, this.onTap, this.link});

  final int index;
  final List<Widget> cells;
  final VoidCallback? onTap;
  final String? link;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  /// Ctrl/Cmd held while clicking = "open in a new tab", as on any web link.
  bool get _newTabKey =>
      HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;

  void _click() {
    if (widget.link != null && _newTabKey) {
      openInNewTab(widget.link!);
    } else {
      widget.onTap?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final clickable = widget.onTap != null || widget.link != null;
    final row = Container(
      decoration: BoxDecoration(
        color: _hover ? AppColors.inputFill : AppColors.white,
        border: const Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: AppTable._indexWidth,
            height: double.infinity,
            alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(border: Border(right: AppTable.columnLine)),
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              // The row number AFTER sorting, like the phone's exports.
              child: Text(fmtInt(widget.index + 1),
                  style: const TextStyle(fontFamily: kMono, fontSize: 12.5, color: AppColors.faint)),
            ),
          ),
          ...widget.cells,
        ],
      ),
    );

    return MouseRegion(
      cursor: clickable ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: !clickable
          ? row
          // Listener for the middle button (a tap recogniser only sees the
          // left one); GestureDetector for ordinary clicks.
          : Listener(
              onPointerDown: (e) {
                if (e.buttons == kMiddleMouseButton && widget.link != null) {
                  openInNewTab(widget.link!);
                }
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _click,
                child: row,
              ),
            ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.width, required this.numeric, required this.child, this.last = false});

  final double width;
  final bool numeric;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: double.infinity,
      decoration: last ? null : const BoxDecoration(border: Border(right: AppTable.columnLine)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Align(
          alignment: numeric ? Alignment.centerRight : Alignment.centerLeft,
          child: DefaultTextStyle.merge(
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.ink,
              // Mono digits line up down the column.
              fontFamily: numeric ? kMono : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}