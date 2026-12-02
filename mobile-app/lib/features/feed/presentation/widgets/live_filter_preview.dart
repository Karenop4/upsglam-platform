import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Capa: Presentation (Feature: feed - Live Filter Preview)
/// Responsabilidad: Aplica la vista previa en tiempo real de los 6 filtros
///   mediante el shader GPU GLSL (`shaders/live_filters.frag`) cuando Impeller
///   lo soporta, con respaldo seguro por `ColorFilter`/`ImageFilter` en Web/tests.
class LiveFilterPreview extends StatelessWidget {
  final String filterCode;
  final int? kernelSize;
  final double? intensity;
  final ui.FragmentProgram? shaderProgram;
  final Widget child;

  const LiveFilterPreview({
    super.key,
    required this.filterCode,
    this.kernelSize,
    this.intensity,
    this.shaderProgram,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (filterCode == 'ORIGINAL') return child;

    final program = shaderProgram;
    if (program != null && ui.ImageFilter.isShaderFilterSupported) {
      final mode = switch (filterCode) {
        'MEDIA' => 1.0,
        'NITIDEZ' => 2.0,
        'LAPLACIANO' => 3.0,
        'EXTRA_1' => 4.0,
        'UPS_IDENTITY' => 5.0,
        'EXTRA_2' => 6.0,
        _ => 0.0,
      };
      if (mode > 0.0) {
        final shader = program.fragmentShader();
        shader.setFloat(2, mode);
        shader.setFloat(3, (kernelSize ?? 10).toDouble());
        shader.setFloat(4, intensity ?? 1.0);
        Widget filtered = ImageFiltered(
          imageFilter: ui.ImageFilter.shader(shader),
          child: child,
        );
        if (filterCode == 'UPS_IDENTITY') {
          filtered = _withUpsPlaque(filtered, intensity ?? 0.85);
        }
        return filtered;
      }
    }

    return _buildFallbackPreview();
  }

  Widget _buildFallbackPreview() {
    final tint = _fallbackTint(
      filterCode,
      kernelSize: kernelSize,
      intensity: intensity,
    );
    Widget result = tint == null ? child : ColorFiltered(colorFilter: tint, child: child);

    if (filterCode == 'MEDIA') {
      final k = (kernelSize ?? 5).clamp(3, 15);
      final sigma = 1.2 + ((k - 3) / 12.0) * 6.8;
      result = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: result,
      );
    } else if (filterCode == 'EXTRA_1') {
      final shift = ((kernelSize ?? 10).clamp(2, 30)) * 0.45;
      final glowAlpha = (((intensity ?? 1.0) / 3.0).clamp(0.12, 0.55));
      result = Stack(
        fit: StackFit.expand,
        children: [
          result,
          IgnorePointer(
            child: Transform.translate(
              offset: Offset(-shift, 0),
              child: Opacity(
                opacity: glowAlpha,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.mode(
                    Color(0xFF00F5FF),
                    BlendMode.screen,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Transform.translate(
              offset: Offset(shift, 0),
              child: Opacity(
                opacity: glowAlpha * 0.85,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.mode(
                    Color(0xFFFF28D2),
                    BlendMode.screen,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      );
    } else if (filterCode == 'UPS_IDENTITY') {
      final cellPx = (kernelSize ?? 10).clamp(6, 24).toDouble();
      result = _withUpsPlaque(
        Stack(
          fit: StackFit.expand,
          children: [
            result,
            IgnorePointer(
              child: CustomPaint(
                painter: _HalftoneOverlayPainter(spacing: cellPx * 1.1),
              ),
            ),
          ],
        ),
        intensity ?? 0.85,
      );
    } else if (filterCode == 'EXTRA_2') {
      final cells = (kernelSize ?? 80).clamp(32, 160).toDouble();
      final stepPx = (1100.0 / cells).clamp(6.0, 34.0);
      result = Stack(
        fit: StackFit.expand,
        children: [
          result,
          IgnorePointer(
            child: CustomPaint(
              painter: _PixelGridOverlayPainter(cellSize: stepPx),
            ),
          ),
        ],
      );
    }
    return result;
  }

  Widget _withUpsPlaque(Widget base, double rawOpacity) {
    final logoOpacity = rawOpacity.clamp(0.0, 1.0);
    if (logoOpacity <= 0.02) return base;
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        Positioned(
          right: 16,
          bottom: 16,
          child: IgnorePointer(
            child: Opacity(
              opacity: logoOpacity,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBE7B8),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF002855), width: 1.5),
                ),
                child: const Text(
                  'UPS GLAM',
                  style: TextStyle(
                    color: Color(0xFF002855),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static ColorFilter? _fallbackTint(
    String code, {
    int? kernelSize,
    double? intensity,
  }) {
    switch (code) {
      case 'UPS_IDENTITY':
        final t = ((intensity ?? 0.85) / 1.0).clamp(0.25, 1.0);
        return ColorFilter.matrix(<double>[
          0.30 + 0.15 * (1 - t), 0.59, 0.11, 0, 18 * t,
          0.25, 0.52 + 0.15 * (1 - t), 0.10, 0, 12 * t,
          0.10, 0.20, 0.10 + 0.35 * (1 - t), 0, 75 * t,
          0, 0, 0, 1, 0,
        ]);
      case 'NITIDEZ':
        final boost = ((intensity ?? 1.0) / 5.0).clamp(0.05, 1.0);
        final c = 1.15 + boost * 0.85;
        final side = -0.04 - boost * 0.12;
        final off = -10.0 - boost * 38.0;
        return ColorFilter.matrix(<double>[
          c, side, side, 0, off,
          side, c, side, 0, off,
          side, side, c, 0, off,
          0, 0, 0, 1, 0,
        ]);
      case 'MEDIA':
        return const ColorFilter.matrix(<double>[
          0.92, 0.04, 0.04, 0, 14,
          0.04, 0.92, 0.04, 0, 14,
          0.04, 0.04, 0.92, 0, 14,
          0, 0, 0, 1, 0,
        ]);
      case 'LAPLACIANO':
        final edgeBoost = ((intensity ?? 1.0) / 3.0).clamp(0.1, 1.0);
        final gain = 0.85 + edgeBoost * 1.15;
        final bias = -85.0 - edgeBoost * 55.0;
        return ColorFilter.matrix(<double>[
          0.55 * gain, 1.10 * gain, 0.25 * gain, 0, bias,
          0.55 * gain, 1.10 * gain, 0.25 * gain, 0, bias,
          0.55 * gain, 1.10 * gain, 0.25 * gain, 0, bias,
          0, 0, 0, 1, 0,
        ]);
      case 'EXTRA_1':
        final glow = ((intensity ?? 1.0) / 3.0).clamp(0.1, 1.0);
        return ColorFilter.matrix(<double>[
          0.95 + glow * 0.45, -0.15, 0.15, 0, 10 * glow,
          -0.12, 0.72 + glow * 0.20, 0.28, 0, 8 * glow,
          0.18, 0.10, 1.15 + glow * 0.45, 0, 26 * glow,
          0, 0, 0, 1, 0,
        ]);
      case 'EXTRA_2':
        final k = ((kernelSize ?? 80) / 160.0).clamp(0.2, 1.0);
        final sat = 1.45 - k * 0.2;
        return ColorFilter.matrix(<double>[
          sat, -0.12, -0.12, 0, -12,
          -0.12, sat, -0.12, 0, -12,
          -0.12, -0.12, sat + 0.05, 0, -8,
          0, 0, 0, 1, 0,
        ]);
      default:
        return null;
    }
  }
}

class _HalftoneOverlayPainter extends CustomPainter {
  final double spacing;

  const _HalftoneOverlayPainter({required this.spacing});

  @override
  void paint(Canvas canvas, Size size) {
    final step = spacing.clamp(7.0, 28.0);
    final paint = Paint()
      ..color = const Color(0xFF002855).withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    final radius = (step * 0.24).clamp(1.2, 5.5);

    var row = 0;
    for (double y = 0; y < size.height; y += step) {
      final xOffset = row.isOdd ? step * 0.5 : 0.0;
      for (double x = xOffset; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
      row++;
    }
  }

  @override
  bool shouldRepaint(covariant _HalftoneOverlayPainter oldDelegate) =>
      oldDelegate.spacing != spacing;
}

class _PixelGridOverlayPainter extends CustomPainter {
  final double cellSize;

  const _PixelGridOverlayPainter({required this.cellSize});

  @override
  void paint(Canvas canvas, Size size) {
    final step = cellSize.clamp(6.0, 36.0);
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..strokeWidth = 0.8;

    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PixelGridOverlayPainter oldDelegate) =>
      oldDelegate.cellSize != cellSize;
}
