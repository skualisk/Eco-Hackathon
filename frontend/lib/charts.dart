import 'package:flutter/material.dart';

import 'theme.dart';

/// A small line chart with three value labels and optional x labels.
class LineChart extends StatelessWidget {
  const LineChart(this.values,
      {super.key, this.labels = const [], this.color = accent});
  final List<double> values;
  final List<String> labels;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 160,
        width: double.infinity,
        child: CustomPaint(painter: _ChartPainter(values, labels, color)),
      );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.values, this.labels, this.color);
  final List<double> values;
  final List<String> labels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var low = values.reduce((a, b) => a < b ? a : b);
    var high = values.reduce((a, b) => a > b ? a : b);
    final room = (high - low) * 0.15 + 0.1;
    low -= room;
    high += room;
    const left = 40.0;
    final height = size.height - 18;
    final step = (size.width - left - 14) / (values.length - 1);
    Offset point(int i) => Offset(
        left + i * step, height * (high - values[i]) / (high - low));

    void text(String value, Offset at) {
      final painter = TextPainter(
        text: TextSpan(
            text: value, style: const TextStyle(color: muted, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, at);
    }

    final grid = Paint()..color = outline;
    for (var i = 0; i <= 2; i++) {
      final y = 6 + (height - 12) * i / 2;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      text((high - (high - low) * y / height).toStringAsFixed(1),
          Offset(0, y - 6));
    }

    final line = Paint()
      ..color = color
      ..strokeWidth = 2.5;
    for (var i = 1; i < values.length; i++) {
      canvas.drawLine(point(i - 1), point(i), line);
    }
    for (var i = 0; i < labels.length && i < values.length; i++) {
      canvas.drawCircle(point(i), 3.5, line);
      text(labels[i], Offset(left + i * step - 7, size.height - 12));
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
