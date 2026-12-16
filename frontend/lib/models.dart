double _d(dynamic v) => (v as num).toDouble();

class Segment {
  Segment.fromJson(Map<String, dynamic> j)
      : index = j['index'] as int,
        name = j['name'] as String,
        status = j['status'] as String,
        verifying = j['verifying'] as bool,
        startM = _d(j['start_m']),
        endM = _d(j['end_m']),
        lossRate = _d(j['loss_rate']),
        pressureDrop = _d(j['pressure_drop']),
        expectedDrop = _d(j['expected_drop']),
        severity = j['severity'] as String,
        confidence = j['confidence'] as int?,
        estimatedM = (j['estimated_position_m'] as num?)?.toDouble(),
        detectedAt = j['detected_at'] as String?;

  final int index;
  final String name, status, severity;
  final bool verifying;
  final double startM, endM, lossRate, pressureDrop, expectedDrop;
  final int? confidence;
  final double? estimatedM;
  final String? detectedAt;
}

class Node {
  Node.fromJson(Map<String, dynamic> j)
      : name = j['node'] as String,
        flow = _d(j['flow']),
        pressure = _d(j['pressure']);
  final String name;
  final double flow, pressure;
}

class LeakEvent {
  LeakEvent.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        segment = j['segment'] as String,
        level = j['level'] as String,
        state = j['state'] as String,
        lossRate = _d(j['loss_rate']),
        detectedAt = j['detected_at'] as String,
        confirmedAt = j['confirmed_at'] as String?,
        closedAt = j['closed_at'] as String?,
        repairedBy = j['repaired_by'] as String?,
        description = j['description'] as String?;

  final int id;
  final String segment, level, state, detectedAt;
  final double lossRate;
  final String? confirmedAt, closedAt, repairedBy;

  /// Optional note the employee typed when plugging the leak.
  final String? description;
}

class NetworkState {
  NetworkState.fromJson(Map<String, dynamic> j)
      : segments = (j['segments'] as List)
            .map((s) => Segment.fromJson(s as Map<String, dynamic>))
            .toList(),
        nodes = (j['nodes'] as List)
            .map((n) => Node.fromJson(n as Map<String, dynamic>))
            .toList(),
        events = (j['events'] as List)
            .map((e) => LeakEvent.fromJson(e as Map<String, dynamic>))
            .toList(),
        message = j['message'] as String,
        health = _d(j['health']),
        lossLpm = _d(j['loss_lpm']),
        dailyCostInr = _d(j['daily_cost_inr']),
        savedLitres = _d(j['saved_litres']),
        savedInr = _d(j['saved_inr']),
        lostLitres = _d(j['lost_litres']),
        noise = j['noise'] as bool,
        healthHistory = (j['health_history'] as List).map(_d).toList();

  final List<Segment> segments;
  final List<Node> nodes;
  final List<LeakEvent> events;
  final String message;
  final double health, lossLpm, dailyCostInr;
  final double savedLitres, savedInr, lostLitres;
  final bool noise;
  final List<double> healthHistory;
}
