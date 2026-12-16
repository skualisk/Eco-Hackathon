import 'package:flutter/material.dart';

import '../api.dart';
import '../map_pipe.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'segment_detail.dart';

void openSegment(BuildContext context, Network network, int index) =>
    Navigator.push(context,
      MaterialPageRoute(builder: (_) => SegmentScreen(network, index)));

class OverviewScreen extends StatelessWidget {
  const OverviewScreen(this.network, {super.key});
  final Network network;

  Widget _stat(String label, String value, String note, Color color, IconData icon) =>
    Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: outline),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label.toUpperCase(), style: const TextStyle(
            color: muted, fontSize: 10, letterSpacing: 1.1, fontWeight: FontWeight.w700))),
          Icon(icon, color: color, size: 18),
        ]),
        const SizedBox(height: 13),
        Text(value, style: TextStyle(color: ink, fontSize: 27,
          fontWeight: FontWeight.w800, letterSpacing: -.8)),
        const SizedBox(height: 5),
        Text(note, style: const TextStyle(color: muted, fontSize: 11, height: 1.4)),
      ]),
    );

  Widget _card(BuildContext context, Segment s) => Container(
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: statusColor(s.status).withAlpha(75)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openSegment(context, network, s.index),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(s.name, style: const TextStyle(
              color: ink, fontWeight: FontWeight.w800, fontSize: 14))),
            Pill(s.status),
          ]),
          const SizedBox(height: 12),
          Text('${s.startM.round()} — ${s.endM.round()} m',
            style: const TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 5),
          Text(s.detectedAt == null ? 'No leak detected' :
            'Detected ${formatTime(s.detectedAt)} · ${s.lossRate.toStringAsFixed(1)} L/min',
            style: const TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 13),
          if (!network.canRepair)
            const Text('REPAIR ACCESS: EMPLOYEES ONLY', style: TextStyle(
              color: muted, fontSize: 9, letterSpacing: .7))
          else if (s.verifying)
            const Text('VERIFYING REPAIR…', style: TextStyle(color: accent, fontSize: 11))
          else
            Align(alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: s.detectedAt == null ? null :
                  () => send(context, network, '/dashboard/plug/${s.name}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent, side: const BorderSide(color: outline),
                  visualDensity: VisualDensity.compact),
                child: const Text('Plug leak')),
            ),
        ]),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = network.state!;
    final leaks = s.segments.where((x) => x.status == 'leak').length;
    final possible = s.segments.where((x) => x.status == 'suspect').length;
    final color = leaks > 0 ? red : (possible > 0 ? amber : green);
    return PageBody(children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('NETWORK OVERVIEW', style: TextStyle(color: accent, fontSize: 10,
            fontWeight: FontWeight.w800, letterSpacing: 1.8)),
          SizedBox(height: 7),
          Text('Pipeline intelligence', style: TextStyle(color: ink,
            fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -1)),
          SizedBox(height: 5),
          Text('Live visibility across your water distribution network.',
            style: TextStyle(color: muted, fontSize: 13)),
        ])),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(color: green.withAlpha(20),
            borderRadius: BorderRadius.circular(30), border: Border.all(color: green.withAlpha(80))),
          child: const Row(children: [
            Icon(Icons.circle, color: green, size: 7), SizedBox(width: 7),
            Text('LIVE SYSTEM', style: TextStyle(color: green, fontSize: 9,
              fontWeight: FontWeight.w800, letterSpacing: 1)),
          ]),
        ),
      ]),
      const SizedBox(height: 22),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: color.withAlpha(15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withAlpha(80)),
        ),
        child: Row(children: [
          Icon(leaks > 0 ? Icons.warning_amber_rounded : Icons.verified_outlined,
            color: color, size: 20),
          const SizedBox(width: 11),
          Expanded(child: Text(
            leaks == 0 && possible > 0
              ? 'Possible leak: inspect the highlighted zone.'
              : s.message,
            style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12))),
        ]),
      ),
      const SizedBox(height: 14),
      Columns(minWidth: 210, max: 4, children: [
        _stat('Leak zones', '$leaks / ${s.segments.length}',
          '$possible zones need attention', leaks > 0 ? red : green, Icons.sensors),
        _stat('Network health', '${s.health.toStringAsFixed(1)}%',
          'Calculated by detection engine', color, Icons.monitor_heart_outlined),
        _stat('Water loss', '${s.lossLpm.toStringAsFixed(1)} L/min',
          '₹${s.dailyCostInr.toStringAsFixed(0)} estimated daily cost',
          s.lossLpm > 0 ? red : green, Icons.water_drop_outlined),
        _stat('Water recovered', '${s.savedLitres.toStringAsFixed(1)} L',
          '₹${s.savedInr.toStringAsFixed(2)} saved · ${s.lostLitres.toStringAsFixed(1)} L lost',
          accent, Icons.recycling_outlined),
      ]),
      const SizedBox(height: 22),
      Row(children: [
        const Expanded(child: Text('Pipeline map', style: TextStyle(
          color: ink, fontSize: 17, fontWeight: FontWeight.w800))),
        Text('1 KM NETWORK  ·  6 SENSOR NODES  ·  5 ZONES',
          style: TextStyle(color: muted, fontSize: 9, letterSpacing: .8)),
      ]),
      const SizedBox(height: 11),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: outline)),
        child: MapPipe(s, onSegmentTap: (i) => openSegment(context, network, i)),
      ),
      const SizedBox(height: 24),
      Row(children: [
        const Expanded(child: Text('Zone diagnostics', style: TextStyle(
          color: ink, fontSize: 17, fontWeight: FontWeight.w800))),
        Text('${s.segments.length} SEGMENTS', style: const TextStyle(
          color: muted, fontSize: 9, letterSpacing: 1)),
      ]),
      const SizedBox(height: 11),
      Columns(minWidth: 270, max: 3, children: [
        for (final segment in s.segments) _card(context, segment),
      ]),
    ]);
  }
}
