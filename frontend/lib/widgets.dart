import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

Color statusColor(String status) => switch (status) {
      'leak' => red,
      'suspect' => amber,
      _ => green,
    };

String statusLabel(String status) => switch (status) {
      'leak' => 'Leak detected',
      'suspect' => 'Possible leak',
      _ => 'Healthy',
    };

String formatTime(String? iso) {
  if (iso == null) return '-';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  final t = DateTime.parse(iso).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.day} ${months[t.month - 1]}, ${two(t.hour)}:${two(t.minute)}';
}

String timeAgo(String iso) {
  final d = DateTime.now().difference(DateTime.parse(iso));
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  return '${d.inHours} h ago';
}

Future<void> send(BuildContext context, Network network, String path,
    [Map<String, dynamic>? body]) async {
  final messenger = ScaffoldMessenger.of(context);
  final error = await network.post(path, body);
  if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error)));
  }
}

/// Rounded bordered box, clickable when [onTap] is given.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.onTap,
    this.color = surface,
    this.border = outline,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color color, border;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      );
}

/// Lays children out in equal columns, as many as fit.
class Columns extends StatelessWidget {
  const Columns({
    super.key,
    required this.children,
    required this.minWidth,
    required this.max,
  });
  final List<Widget> children;
  final double minWidth;
  final int max;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          var count = (box.maxWidth / minWidth).floor().clamp(1, max);
          // Avoid an orphan card, e.g. three tiles and one below.
          if (max == 4 && count == 3) count = 2;
          final width = (box.maxWidth - 12 * (count - 1)) / count;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final child in children)
              SizedBox(width: width, child: child),
          ]);
        },
      );
}

/// Centres page content and limits its width on large screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Text('● ${statusLabel(status)}',
          style: TextStyle(color: color, fontSize: 11)),
    );
  }
}
