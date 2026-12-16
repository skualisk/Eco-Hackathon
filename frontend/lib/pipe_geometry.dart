import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Where the pipeline sits on the map, and how to find a point along it.
///
/// PLACEHOLDER: [originLat]/[originLng] is where node N1 sits. Move it to your
/// real site. The route is a gentle S-curve of [lengthM] metres of pipe, so
/// "230 m along the pipe" (what the engine reports) maps to a real map point.
/// If you have surveyed coordinates for each node, replace the body of the
/// constructor with those points and keep [pointAt] / [slice] as they are.
class PipeRoute {
  PipeRoute({
    this.originLat = 12.9716,
    this.originLng = 77.5946,
    this.lengthM = 1000,
    int samples = 400,
  }) {
    // Local metres: east grows with t, north wiggles in an S.
    final east = <double>[];
    final north = <double>[];
    for (var i = 0; i <= samples; i++) {
      final t = i / samples;
      east.add(1000 * t);
      north.add(120 * math.sin(1.6 * math.pi * t));
    }
    // Arc length of the raw curve, then rescale so it is exactly lengthM.
    final raw = <double>[0];
    for (var i = 1; i < east.length; i++) {
      raw.add(raw[i - 1] +
          math.sqrt(math.pow(east[i] - east[i - 1], 2) +
              math.pow(north[i] - north[i - 1], 2)));
    }
    final scale = lengthM / raw.last;
    final mPerDegLat = 111320.0;
    final mPerDegLng = 111320.0 * math.cos(originLat * math.pi / 180);
    for (var i = 0; i < east.length; i++) {
      _dist.add(raw[i] * scale);
      _points.add(LatLng(originLat + north[i] * scale / mPerDegLat,
          originLng + east[i] * scale / mPerDegLng));
    }
  }

  final double originLat, originLng, lengthM;
  final List<double> _dist = [];
  final List<LatLng> _points = [];

  /// The map position [m] metres along the pipe (clamped to the pipe).
  LatLng pointAt(double m) {
    final d = m.clamp(0.0, lengthM).toDouble();
    var lo = 0, hi = _dist.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (_dist[mid] <= d) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = _dist[hi] - _dist[lo];
    final f = span == 0 ? 0.0 : (d - _dist[lo]) / span;
    return LatLng(
      _points[lo].latitude + (_points[hi].latitude - _points[lo].latitude) * f,
      _points[lo].longitude +
          (_points[hi].longitude - _points[lo].longitude) * f,
    );
  }

  /// The stretch of pipe from [fromM] to [toM], as a polyline.
  List<LatLng> slice(double fromM, double toM) {
    final out = <LatLng>[pointAt(fromM)];
    for (var i = 0; i < _dist.length; i++) {
      if (_dist[i] > fromM && _dist[i] < toM) out.add(_points[i]);
    }
    out.add(pointAt(toM));
    return out;
  }
}
