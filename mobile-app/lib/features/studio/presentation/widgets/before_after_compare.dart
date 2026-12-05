import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Capa: Presentation (Feature: studio - Before/After Compare)
/// Responsabilidad: Visualización de la imagen original y del resultado del
///   filtro GPU superpuestas, con un divisor que se arrastra (o se coloca con
///   un toque) para revelar una u otra. A la izquierda del divisor se ve la
///   original y a la derecha el resultado.
class BeforeAfterCompare extends StatefulWidget {
  final Widget original;
  final Widget result;
  final String originalLabel;
  final String resultLabel;
  final double initialFraction;

  const BeforeAfterCompare({
    super.key,
    required this.original,
    required this.result,
    this.originalLabel = 'Original',
    this.resultLabel = 'Filtro',
    this.initialFraction = 0.5,
  });

  @override
  State<BeforeAfterCompare> createState() => _BeforeAfterCompareState();
}

class _BeforeAfterCompareState extends State<BeforeAfterCompare> {
  late double _fraction = widget.initialFraction.clamp(0.0, 1.0);

  void _moveTo(double dx, double width) {
    if (width <= 0) return;
    setState(() => _fraction = (dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final dividerX = width * _fraction;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _moveTo(d.localPosition.dx, width),
          onHorizontalDragStart: (d) => _moveTo(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) => _moveTo(d.localPosition.dx, width),
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.result,
              ClipRect(
                clipper: _LeftFractionClipper(_fraction),
                child: widget.original,
              ),
              Positioned(
                left: dividerX - 1,
                top: 0,
                bottom: 0,
                width: 2,
                child: const ColoredBox(color: AppColors.champagneLight),
              ),
              Positioned(
                left: dividerX - 18,
                top: 0,
                bottom: 0,
                width: 36,
                child: Center(
                  child: Container(
                    key: const Key('compare-handle'),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppGradients.goldButton,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.compare_arrows_rounded,
                      size: 20,
                      color: AppColors.midnightDeep,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 10,
                child: _CompareLabel(widget.originalLabel),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: _CompareLabel(widget.resultLabel),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LeftFractionClipper extends CustomClipper<Rect> {
  final double fraction;

  const _LeftFractionClipper(this.fraction);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftFractionClipper oldClipper) => oldClipper.fraction != fraction;
}

class _CompareLabel extends StatelessWidget {
  final String text;

  const _CompareLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.champagneLight,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
