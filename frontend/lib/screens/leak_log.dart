import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'overview.dart';

class LeakLogScreen extends StatefulWidget {
  const LeakLogScreen(this.network, {super.key});
  final Network network;

  @override
  State<LeakLogScreen> createState() => _LeakLogScreenState();
}

class _LeakLogScreenState extends State<LeakLogScreen> {
  final _box = TextEditingController();
  Timer? _debounce;
  String _query = ''; // the words being searched for; empty = show everything
  List<LeakEvent>? _results; // backend answer, null until it arrives
  bool _failed = false;
  int _request = 0; // lets us ignore answers to older searches
  String _seen = ''; // the log as it was when we last searched

  /// Changes whenever an event is added, changes state or gets a description.
  String _signature() => [
        for (final e in widget.network.state?.events ?? <LeakEvent>[])
          '${e.id}:${e.state}:${e.repairedBy}:${e.description}'
      ].join('|');

  @override
  void initState() {
    super.initState();
    widget.network.addListener(_onNetwork);
  }

  @override
  void dispose() {
    widget.network.removeListener(_onNetwork);
    _debounce?.cancel();
    _box.dispose();
    super.dispose();
  }

  /// The log keeps changing while the app polls, so redo the search when it does.
  void _onNetwork() {
    if (_query.isEmpty || _signature() == _seen) return;
    _search(_query);
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final words = text.trim();
    if (words.isEmpty) return _clear();
    setState(() => _query = words);
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(words));
  }

  void _clear() {
    _debounce?.cancel();
    _request++; // drop any answer still on its way
    _box.clear();
    setState(() {
      _query = '';
      _results = null;
      _failed = false;
    });
  }

  Future<void> _search(String words) async {
    final id = ++_request;
    _seen = _signature();
    final found = await widget.network.searchEvents(words);
    if (!mounted || id != _request) return;
    setState(() {
      _failed = found == null;
      if (found != null) _results = found;
    });
  }

  Widget _entry(NetworkState state, LeakEvent e) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          onTap: () => openSegment(context, widget.network,
              state.segments.indexWhere((s) => s.name == e.segment)),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Zone ${e.segment}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(
                      'Detected ${formatTime(e.detectedAt)}   '
                      'Confirmed ${formatTime(e.confirmedAt)}   '
                      'Closed ${formatTime(e.closedAt)}\n'
                      'Status: ${e.state} · '
                      '${e.lossRate.toStringAsFixed(1)} L/min'
                      '${e.repairedBy == null ? '' : ' · repaired by ${e.repairedBy}'}',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                    if (e.description != null) ...[
                      const SizedBox(height: 8),
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Icon(Icons.notes, size: 14, color: muted),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                                child: Text(e.description!,
                                    style: const TextStyle(fontSize: 13))),
                          ]),
                    ],
                  ]),
            ),
            const SizedBox(width: 8),
            Pill(e.level),
          ]),
        ),
      );

  Widget _searchBox() => TextField(
        controller: _box,
        onChanged: _onChanged,
        inputFormatters: [LengthLimitingTextInputFormatter(100)],
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search by zone, status, person or description',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _box.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _clear,
                ),
          filled: true,
          fillColor: surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: outline),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final state = widget.network.state!;
    final searching = _query.isNotEmpty;
    final events = searching ? _results : state.events;
    return PageBody(children: [
      const Text('Leak log',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
      const Text('Newest first. Cleared when the backend restarts.',
          style: TextStyle(color: muted)),
      const SizedBox(height: 16),
      _searchBox(),
      const SizedBox(height: 12),
      if (searching && _failed)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('Search is not available right now.',
              style: TextStyle(color: red)),
        ),
      if (searching && events == null && !_failed)
        const Text('Searching...', style: TextStyle(color: muted)),
      if (searching && events != null && events.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
              '${events.length} ${events.length == 1 ? 'result' : 'results'} '
              'for "$_query"',
              style: const TextStyle(color: muted, fontSize: 12)),
        ),
      if (events != null && events.isEmpty)
        Text(
            searching
                ? 'No leaks match "$_query".'
                : 'No leaks detected yet.',
            style: const TextStyle(color: muted)),
      for (final e in events ?? <LeakEvent>[]) _entry(state, e),
    ]);
  }
}
