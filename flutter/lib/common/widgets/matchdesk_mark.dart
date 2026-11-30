import 'package:flutter/material.dart';

class MatchDeskMark extends StatelessWidget {
  const MatchDeskMark({super.key, this.label = 'MatchDesk'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ExcludeSemantics(
          child: SizedBox.square(
            dimension: 28,
            child: CustomPaint(painter: _MatchDeskGlyph()),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _MatchDeskGlyph extends CustomPainter {
  const _MatchDeskGlyph();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 28, 28),
        const Radius.circular(7),
      ),
      Paint()..color = const Color(0xFF101C2C),
    );
    final screen = Paint()
      ..color = const Color(0xFFF0F5FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5.5, 8.5, 11, 8),
        const Radius.circular(1.5),
      ),
      screen,
    );
    final link = Paint()
      ..color = const Color(0xFF50E3C2)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.5;
    canvas.drawLine(const Offset(10, 19), const Offset(14, 19), link);
    canvas.drawLine(const Offset(14, 19), const Offset(14, 13), link);
    canvas.drawLine(const Offset(14, 13), const Offset(18, 13), link);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18, 9, 4.5, 9),
        const Radius.circular(1.3),
      ),
      screen,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MatchDeskGlyph oldDelegate) => false;
}
