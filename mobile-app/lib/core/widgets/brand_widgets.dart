import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Fondo atmosférico azul medianoche inspirado en el brillo del logo UPSGlam.
class UpsGlamBackdrop extends StatelessWidget {
  final Widget child;

  const UpsGlamBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: AppGradients.midnightBackdrop,
      ),
      child: child,
    );
  }
}

/// Emblema del logo UPSGlam con marco redondeado y halo dorado suave.
class UpsGlamLogoBadge extends StatelessWidget {
  final double size;

  const UpsGlamLogoBadge({super.key, this.size = 108});

  @override
  Widget build(BuildContext context) {
    const radius = 4.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.borderSubtle, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.20),
            blurRadius: 28,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: Image.asset(
          'assets/images/upsglam_logo.jpg',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: AppColors.midnightSurface,
              alignment: Alignment.center,
              child: const Icon(
                Icons.camera_alt_outlined,
                color: AppColors.champagneLight,
                size: 40,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Tarjeta elevada con esquinas sutiles de visor de cámara (motivo del logo).
class ViewfinderCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const ViewfinderCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _ViewfinderBracketsPainter(),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.midnightSurface.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.borderDefault),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _ViewfinderBracketsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.champagneLight.withValues(alpha: 0.45)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const inset = 10.0;
    const arm = 16.0;
    const r = 10.0;

    // Top-left bracket
    final tl = Path()
      ..moveTo(inset, inset + arm)
      ..lineTo(inset, inset + r)
      ..quadraticBezierTo(inset, inset, inset + r, inset)
      ..lineTo(inset + arm, inset);

    // Top-right bracket
    final tr = Path()
      ..moveTo(size.width - inset - arm, inset)
      ..lineTo(size.width - inset - r, inset)
      ..quadraticBezierTo(
        size.width - inset,
        inset,
        size.width - inset,
        inset + r,
      )
      ..lineTo(size.width - inset, inset + arm);

    // Bottom-right bracket
    final br = Path()
      ..moveTo(size.width - inset, size.height - inset - arm)
      ..lineTo(size.width - inset, size.height - inset - r)
      ..quadraticBezierTo(
        size.width - inset,
        size.height - inset,
        size.width - inset - r,
        size.height - inset,
      )
      ..lineTo(size.width - inset - arm, size.height - inset);

    canvas
      ..drawPath(tl, paint)
      ..drawPath(tr, paint)
      ..drawPath(br, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Botón principal con degradado dorado champán-oro rosa y texto oscuro de alto contraste.
class GoldGradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;

  const GoldGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1.0 : 0.65,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppGradients.goldButton,
          borderRadius: BorderRadius.circular(16),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: AppColors.gold.withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 54,
              child: Center(
                child: isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.midnightDeep,
                          ),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, color: AppColors.midnightDeep, size: 20),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            label,
                            style: const TextStyle(
                              color: AppColors.midnightDeep,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
