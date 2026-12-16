import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';

/// Drives your simulator: presets, custom leaks, sensor noise.
class DemoLabScreen extends StatefulWidget {
  const DemoLabScreen(this.network, {super.key});
  final Network network;

  @override
  State<DemoLabScreen> createState() => _DemoLabScreenState();
}

class _DemoLabScreenState extends State<DemoLabScreen> {
  static const _scenarios = {
    'healthy': 'Healthy',
    'small_leak': 'Small leak',
    'burst_pipe': 'Burst pipe',
    'double_leak': 'Double leak',
    'slow_seep': 'Slow seep',
  };
  int _segment = 2;
  double _rate = 14;
  double _position = 0.5;

  Widget _slider(String label, double value, double min, double max,
          ValueChanged<double> onChanged) =>
      Row(children: [
        SizedBox(width: 150, child: Text(label)),
        Expanded(
            child: Slider(
                min: min, max: max, value: value, onChanged: onChanged)),
      ]);

  @override
  Widget build(BuildContext context) {
    final state = widget.network.state!;
    final network = widget.network;
    return PageBody(children: [
      const Text('Demo lab',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
      const Text('Break the pipe and watch the engine find it.',
          style: TextStyle(color: muted)),
      const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Scenarios',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in _scenarios.entries)
              OutlinedButton(
                onPressed: () =>
                    send(context, network, '/scenario/${s.key}'),
                child: Text(s.value),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Custom leak',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in state.segments)
              ChoiceChip(
                label: Text(s.name),
                selected: _segment == s.index,
                onSelected: (_) => setState(() => _segment = s.index),
              ),
          ]),
          _slider('Size ${_rate.toStringAsFixed(1)} L/min', _rate, 1, 50,
              (v) => setState(() => _rate = v)),
          _slider('Position ${(_position * 100).round()}%', _position, 0, 1,
              (v) => setState(() => _position = v)),
          FilledButton.icon(
            icon: const Icon(Icons.water_drop),
            label: const Text('Inject leak'),
            onPressed: () => send(context, network, '/inject-leak', {
              'segment': state.segments[_segment].name,
              'leak_rate': double.parse(_rate.toStringAsFixed(1)),
              'position': _position,
            }),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        child: Row(children: [
          const Expanded(child: Text('Sensor noise')),
          Switch(
            value: state.noise,
            onChanged: (on) => send(context, network, '/noise/$on'),
          ),
        ]),
      ),
    ]);
  }
}
