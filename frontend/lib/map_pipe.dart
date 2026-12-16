import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'models.dart';
import 'pipe_geometry.dart';
import 'theme.dart';
import 'widgets.dart';

/// The live pipeline drawn on a map: coloured zones, node readings, moving
/// water and spraying leaks. Replaces the old straight-bar FlowPipe.
class MapPipe extends StatefulWidget {
  const MapPipe(this.state,
      {super.key, this.selected, required this.onSegmentTap});
  final NetworkState state;
  final int? selected;
  final ValueChanged<int> onSegmentTap;

  @override
  State<MapPipe> createState() => _MapPipeState();
}

class _MapPipeState extends State<MapPipe> with TickerProviderStateMixin {
  // Optional CARTO key (free at https://carto.com/basemaps/apikey). Pass it with
  //   flutter run -d chrome --dart-define=CARTO_KEY=your_key
  // Without a key the map uses plain OpenStreetMap tiles, darkened to match.
  static const _cartoKey = String.fromEnvironment('CARTO_KEY');
  static bool get _useCarto => _cartoKey.isNotEmpty;
  static const _osmTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const _cartoTiles =
      'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png'
      '?key=$_cartoKey';

  /// Drives leak spray and repair ripples.
  late final AnimationController _clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();

  /// Drives the water droplets travelling along the pipe.
  late final AnimationController _flow = AnimationController(
      vsync: this, duration: const Duration(seconds: 12))
    ..repeat();

  final MapController _map = MapController();
  final PipeRoute _route = PipeRoute();
  late final List<LatLng> _whole = _route.slice(0, _route.lengthM);

  static const _fitPadding = EdgeInsets.fromLTRB(60, 90, 60, 110);

  @override
  void dispose() {
    _clock.dispose();
    _flow.dispose();
    _map.dispose();
    super.dispose();
  }

  double _nodeM(NetworkState s, int i) =>
      i < s.segments.length ? s.segments[i].startM : s.segments.last.endM;

  /// Metres along the pipe where a leak is drawn: the engine's estimate,
  /// else mid-segment.
  double _leakM(Segment s) {
    final at = s.estimatedM;
    final fraction = at == null
        ? 0.5
        : ((at - s.startM) / (s.endM - s.startM)).clamp(0.05, 0.95);
    return s.startM + fraction * (s.endM - s.startM);
  }

  List<Polyline> _lines(NetworkState s) {
    final lines = <Polyline>[
      Polyline(
        points: _whole,
        strokeWidth: 16,
        color: const Color(0xFF103B63),
        borderStrokeWidth: 2,
        borderColor: const Color(0xFF8EAFC5),
      ),
    ];
    Polyline zone(Segment seg, bool selected) => Polyline(
          points: _route.slice(seg.startM, seg.endM),
          strokeWidth: 10,
          strokeCap: StrokeCap.butt,
          color: statusColor(seg.status)
              .withAlpha(seg.status == 'ok' ? 110 : 220),
          borderStrokeWidth: selected ? 3 : 0,
          borderColor: Colors.white,
        );
    // The selected zone goes last so its outline is on top.
    for (final seg in s.segments) {
      if (seg.index != widget.selected) lines.add(zone(seg, false));
    }
    for (final seg in s.segments) {
      if (seg.index == widget.selected) lines.add(zone(seg, true));
    }
    return lines;
  }

  Widget _nodeMarker(Node node, bool compact) {
    final label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(node.name,
            style: const TextStyle(
                color: ink, fontSize: 11, fontWeight: FontWeight.bold)),
        if (!compact) ...[
          Text('${node.pressure.toStringAsFixed(2)} bar',
              style: const TextStyle(color: muted, fontSize: 10)),
          Text('${node.flow.toStringAsFixed(1)} L/m',
              style: const TextStyle(color: muted, fontSize: 10)),
        ],
      ]),
    );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: const BoxDecoration(
              shape: BoxShape.circle, color: Color(0xFFBFD6E6)),
          child: Center(
            child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                    shape: BoxShape.circle, color: background)),
          ),
        ),
        Positioned(
            bottom: 24, left: -40, right: -40, child: Center(child: label)),
      ],
    );
  }

  Widget _zoneChip(Segment seg) {
    final selected = widget.selected == seg.index;
    return Align(
      alignment: Alignment.topCenter,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => widget.onSegmentTap(seg.index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xF2FFFFFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: selected ? const Color(0xFF103B63) : statusColor(seg.status),
                  width: selected ? 2 : 1),
            ),
            child: Text(seg.name,
                style: const TextStyle(
                    color: ink,
                    fontSize: 11,
                    fontWeight: FontWeight.bold)),
          ),
        ),
      ),
    );
  }

  List<Marker> _fixedMarkers(NetworkState s, bool compact) => [
        for (var i = 0; i < s.nodes.length; i++)
          Marker(
            point: _route.pointAt(_nodeM(s, i)),
            width: 20,
            height: 20,
            child: _nodeMarker(s.nodes[i], compact),
          ),
        for (final seg in s.segments)
          Marker(
            point: _route.pointAt((seg.startM + seg.endM) / 2),
            width: 76,
            height: 80, // chip sits in the top half, clear of the pipe
            child: _zoneChip(seg),
          ),
      ];

  List<Marker> _movingMarkers(NetworkState s) {
    const drops = 14;
    final markers = <Marker>[
      for (var i = 0; i < drops; i++)
        Marker(
          point: _route.pointAt(((_flow.value + i / drops) % 1.0) *
              _route.lengthM),
          width: 7,
          height: 7,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: accent.withAlpha(230)),
            ),
          ),
        ),
    ];
    for (final seg in s.segments) {
      if (seg.status == 'ok' && !seg.verifying) continue;
      final at = _leakM(seg);
      markers.add(Marker(
        point: _route.pointAt(at),
        width: 170,
        height: 170,
        child: IgnorePointer(
          child: CustomPaint(
            painter: _LeakPainter(
              status: seg.status,
              verifying: seg.verifying,
              t: _clock.value,
              label: seg.estimatedM == null
                  ? null
                  : '~${seg.estimatedM!.round()} m',
            ),
          ),
        ),
      ));
    }
    return markers;
  }

  Widget _button(IconData icon, String tip, VoidCallback onPressed) =>
      IconButton.filledTonal(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return LayoutBuilder(builder: (context, box) {
      final compact = box.maxWidth < 700;
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 500,
          child: Stack(children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                backgroundColor: background,
                initialCameraFit: CameraFit.coordinates(
                    coordinates: _whole, padding: _fitPadding),
                minZoom: 3,
                maxZoom: 19,
                // No scroll-wheel zoom, so the page can still scroll
                // when the cursor is over the map.
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.drag |
                      InteractiveFlag.pinchZoom |
                      InteractiveFlag.doubleTapZoom |
                      InteractiveFlag.flingAnimation,
                ),
              ),
              children: [
                if (_useCarto)
                  TileLayer(
                    urlTemplate: _cartoTiles,
                    userAgentPackageName: 'com.example.leakwatch',
                  )
                else
                  TileLayer(
                    urlTemplate: _osmTiles,
                    userAgentPackageName: 'com.example.leakwatch',
                  ),
                PolylineLayer(polylines: _lines(s)),
                MarkerLayer(markers: _fixedMarkers(s, compact)),
                AnimatedBuilder(
                  animation: Listenable.merge([_clock, _flow]),
                  builder: (_, __) =>
                      MarkerLayer(markers: _movingMarkers(s)),
                ),
                SimpleAttributionWidget(
                  source: Text(
                      _useCarto
                          ? '© OpenStreetMap contributors © CARTO'
                          : '© OpenStreetMap contributors',
                      style: const TextStyle(fontSize: 10)),
                  backgroundColor: const Color(0xE6FFFFFF),
                ),
              ],
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Column(children: [
                _button(Icons.add, 'Zoom in', () {
                  final c = _map.camera;
                  _map.move(c.center, c.zoom + 1);
                }),
                _button(Icons.remove, 'Zoom out', () {
                  final c = _map.camera;
                  _map.move(c.center, c.zoom - 1);
                }),
                _button(Icons.center_focus_strong, 'Fit pipeline', () {
                  _map.fitCamera(CameraFit.coordinates(
                      coordinates: _whole, padding: _fitPadding));
                }),
              ]),
            ),
          ]),
        ),
      );
    });
  }
}

/// Spray for a leak, or a ripple while a repair is being verified.
class _LeakPainter extends CustomPainter {
  _LeakPainter(
      {required this.status,
      required this.verifying,
      required this.t,
      this.label});
  final String status;
  final bool verifying;
  final double t;
  final String? label;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    if (verifying) {
      canvas.drawCircle(
        centre,
        6 + t * 28,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent.withAlpha((255 * (1 - t)).round()),
      );
      return;
    }
    final isLeak = status == 'leak';
    final drops = isLeak ? 22 : 5;
    final spread = isLeak ? 70.0 : 14.0;
    for (var i = 0; i < drops; i++) {
      final p = (t + i / drops) % 1.0;
      final side = ((i * 7) % drops) / drops - 0.5;
      canvas.drawCircle(
        centre + Offset(side * spread * p, 55 * p * p),
        3.2 * (1 - p * 0.5),
        Paint()..color = accent.withAlpha((255 * (1 - p)).round()),
      );
    }
    canvas.drawCircle(centre, 8, Paint()..color = Colors.white);
    canvas.drawCircle(centre, 6, Paint()..color = statusColor(status));
    if (label != null) {
      final text = TextPainter(
        text: TextSpan(
            text: label,
            style: TextStyle(
                color: statusColor(status),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                shadows: const [Shadow(blurRadius: 4, color: Colors.black)])),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, centre + Offset(-text.width / 2, 68));
    }
  }

  @override
  bool shouldRepaint(_LeakPainter old) => true;
}
