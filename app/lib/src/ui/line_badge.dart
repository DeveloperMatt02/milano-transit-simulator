import 'package:flutter/material.dart';
import 'package:transit_core/transit_core.dart';

import '../theme/noorda.dart';

/// A line's square badge in the Noorda style: its colour, text that meets WCAG AA on it.
class LineBadge extends StatelessWidget {
  const LineBadge(this.lineId, {super.key, this.mode = TransitMode.metro, this.size = 26});

  final String lineId;
  final TransitMode mode;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final color = p.lineColor(lineId, mode);
    // Sized by its text (at least a square), never stretched by its parent.
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              lineId,
              style: TextStyle(
                fontFamily: fontArchivo,
                fontWeight: FontWeight.w800,
                fontSize: size * 0.5,
                height: 1,
                letterSpacing: -0.2,
                color: badgeTextOn(color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
