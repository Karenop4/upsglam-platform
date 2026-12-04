import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../studio/domain/entities/filter_option.dart';
import 'filter_catalog_presets.dart';

/// Capa: Presentation (Feature: feed - Filter Controls & Carousel)
/// Responsabilidad: Widgets reutilizables para el carrusel horizontal de filtros
///   y las barras deslizables en tiempo real de tamaño e intensidad.
class FilterCarousel extends StatelessWidget {
  final List<FilterOption> filters;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const FilterCarousel({
    super.key,
    required this.filters,
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final filter = filters[index];
          final isSelected = index == selectedIndex;
          return GestureDetector(
            onTap: () => onSelect(index),
            child: SizedBox(
              width: 66,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 54,
                    height: 54,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected
                            ? AppColors.champagneLight
                            : AppColors.borderDefault,
                        width: isSelected ? 2.4 : 1,
                      ),
                    ),
                    child: CircleAvatar(
                      backgroundColor: isSelected
                          ? AppColors.midnightGlow
                          : AppColors.midnightElevated,
                      child: Icon(
                        filterIcon(filter.code),
                        size: 22,
                        color: isSelected
                            ? AppColors.champagneLight
                            : AppColors.gold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    filterShortLabel(filter),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w400,
                      color: isSelected
                          ? AppColors.champagneLight
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class FilterSlidersPanel extends StatelessWidget {
  final FilterOption filter;
  final int? kernelSize;
  final double? intensity;
  final ValueChanged<int> onKernelSizeChanged;
  final ValueChanged<double> onIntensityChanged;

  const FilterSlidersPanel({
    super.key,
    required this.filter,
    required this.kernelSize,
    required this.intensity,
    required this.onKernelSizeChanged,
    required this.onIntensityChanged,
  });

  @override
  Widget build(BuildContext context) {
    final kSpec = filter.parameterByName('kernelSize');
    final iSpec = filter.parameterByName('intensity');
    if (kSpec == null && iSpec == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (kSpec != null)
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    '${filterKernelLabel(filter.code)}: ${kernelSize ?? kSpec.defaultValue.round()}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.champagneLight,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Expanded(child: _buildKernelSlider(kSpec)),
              ],
            ),
          if (iSpec != null)
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    '${filterIntensityLabel(filter.code)}: ${(intensity ?? iSpec.defaultValue).toStringAsFixed(1)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.champagneLight,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: (intensity ?? iSpec.defaultValue)
                        .clamp(iSpec.min, iSpec.max),
                    min: iSpec.min,
                    max: iSpec.max,
                    activeColor: AppColors.gold,
                    inactiveColor: Colors.white24,
                    onChanged: onIntensityChanged,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildKernelSlider(FilterParameterSpec kSpec) {
    final allowed = kSpec.allowedValues;
    if (allowed != null && allowed.length > 1) {
      final current = (kernelSize ?? kSpec.defaultValue.round()).toDouble();
      var closestIdx = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < allowed.length; i++) {
        final d = (allowed[i] - current).abs();
        if (d < bestDist) {
          bestDist = d;
          closestIdx = i;
        }
      }
      return Slider(
        value: closestIdx.toDouble(),
        min: 0,
        max: (allowed.length - 1).toDouble(),
        divisions: allowed.length - 1,
        activeColor: AppColors.gold,
        inactiveColor: Colors.white24,
        onChanged: (idx) => onKernelSizeChanged(allowed[idx.round()].round()),
      );
    }

    final span = (kSpec.max - kSpec.min).round();
    return Slider(
      value: (kernelSize ?? kSpec.defaultValue.round())
          .toDouble()
          .clamp(kSpec.min, kSpec.max),
      min: kSpec.min,
      max: kSpec.max,
      divisions: span > 0 ? span : 1,
      activeColor: AppColors.gold,
      inactiveColor: Colors.white24,
      onChanged: (v) => onKernelSizeChanged(v.round()),
    );
  }
}
