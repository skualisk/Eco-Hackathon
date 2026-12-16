import 'package:flutter/material.dart';

import '../api.dart';
import '../charts.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class SegmentScreen extends StatelessWidget {
  const SegmentScreen(this.network, this.index, {super.key});
  final Network network;
  final int index;

  /// Asks for an optional description, then plugs the leak. Cancel does nothing.
  Future<void> _plug(BuildContext context, Segment s) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _PlugDialog(s.name),
    );
    if (note == null || !context.mounted) return; // cancelled
    await send(context, network, '/dashboard/plug/${s.name}',
        note.isEmpty ? null : {'description': note});
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: muted))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ]),
      );

  Widget _health(NetworkState state, Segment s) => Panel(
        child: Row(children: [
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(fit: StackFit.expand, children: [
              CircularProgressIndicator(
                value: state.health / 100,
                strokeWidth: 8,
                color: statusColor(s.status),
                backgroundColor: outline,
              ),
              Center(
                child: Text(state.health.toStringAsFixed(1),
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold)),
              ),
            ]),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Pipeline health index'),
                  const Text('100 minus the percentage of water being lost',
                      style: TextStyle(color: muted, fontSize: 12)),
                  const SizedBox(height: 8),
                  Pill(s.status),
                ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: network,
      builder: (context, _) {
        final state = network.state!;
        final s = state.segments[index];
        final at = s.estimatedM;
        return Scaffold(
          appBar: AppBar(
              backgroundColor: background, title: Text('Zone ${s.name}')),
          body: PageBody(children: [
            if (network.offline)
              const Text('Backend unreachable. Showing old data.',
                  style: TextStyle(color: red)),
            _health(state, s),
            const SizedBox(height: 12),
            Panel(
              child: Column(children: [
                _row('Detected at', formatTime(s.detectedAt)),
                _row('Water loss', '${s.lossRate.toStringAsFixed(2)} L/min'),
                _row('Severity', s.severity),
                _row('Confidence',
                    s.confidence == null ? '-' : '${s.confidence}%'),
                _row('Estimated position',
                    at == null ? '-' : 'about ${at.round()} m from reservoir'),
                _row('Pressure drop',
                    '${s.pressureDrop.toStringAsFixed(3)} bar'),
                _row('Expected if healthy',
                    '${s.expectedDrop.toStringAsFixed(3)} bar'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: !network.canRepair
                      ? const Text('Repairs: employees only',
                          style: TextStyle(color: muted))
                      : s.verifying
                      ? const Text('Verifying repair...',
                          style: TextStyle(color: accent))
                      : FilledButton(
                          onPressed:
                              s.detectedAt == null ? null : () => _plug(context, s),
                          child: const Text('Plug leak')),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pressure along the pipeline (bar)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    LineChart(
                      [for (final n in state.nodes) n.pressure],
                      labels: [for (final n in state.nodes) n.name],
                    ),
                  ]),
            ),
            const SizedBox(height: 12),
            Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Health index, last 2 minutes',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    LineChart(state.healthHistory, color: green),
                  ]),
            ),
          ]),
        );
      },
    );
  }
}

/// Asks for an optional description. Pops null on Cancel, otherwise the
/// trimmed text (empty if the box was left blank).
class _PlugDialog extends StatefulWidget {
  const _PlugDialog(this.zone);
  final String zone;

  @override
  State<_PlugDialog> createState() => _PlugDialogState();
}

class _PlugDialogState extends State<_PlugDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: surface,
        title: Text('Plug leak in zone ${widget.zone}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Optional. Shows in the leak log, e.g. what was repaired.',
                  style: TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _text.text.trim()),
              child: const Text('Plug leak')),
        ],
      );
}
