import 'package:flutter/material.dart';

import '../../../studio/domain/entities/filter_option.dart';

/// Capa: Presentation (Feature: feed - Filter Presets & Labels)
/// Responsabilidad: Catálogo de respaldo y etiquetas amigables para el carrusel
///   y controles deslizables de filtros.
const originalFilterOption = FilterOption(
  code: 'ORIGINAL',
  displayName: 'Original',
  description: 'Sin filtro',
  kind: 'NONE',
);

const fallbackFilterCatalog = <FilterOption>[
  FilterOption(
    code: 'MEDIA',
    displayName: 'Suavizado',
    description: 'Filtro de Media (Box Blur)',
    kind: 'CONVOLUTION',
    parameters: [
      FilterParameterSpec(
        name: 'kernelSize',
        type: 'int',
        defaultValue: 5,
        min: 3,
        max: 15,
        allowedValues: [3, 5, 7, 9, 11, 13, 15],
      ),
    ],
  ),
  FilterOption(
    code: 'NITIDEZ',
    displayName: 'Nitidez',
    description: 'Realce de altas frecuencias',
    kind: 'CONVOLUTION',
    parameters: [
      FilterParameterSpec(
        name: 'intensity',
        type: 'float',
        defaultValue: 1.0,
        min: 0.1,
        max: 5.0,
      ),
    ],
  ),
  FilterOption(
    code: 'LAPLACIANO',
    displayName: 'Bordes',
    description: 'Operador Laplaciano 2D',
    kind: 'CONVOLUTION',
    parameters: [
      FilterParameterSpec(
        name: 'intensity',
        type: 'float',
        defaultValue: 1.0,
        min: 0.2,
        max: 3.0,
      ),
    ],
  ),
  FilterOption(
    code: 'EXTRA_1',
    displayName: 'Neón Cyber',
    description: 'Glitch cromático RGB + contornos neón cian/magenta',
    kind: 'NONLINEAR_CONVOLUTION',
    parameters: [
      FilterParameterSpec(
        name: 'kernelSize',
        type: 'int',
        defaultValue: 10,
        min: 2,
        max: 30,
      ),
      FilterParameterSpec(
        name: 'intensity',
        type: 'float',
        defaultValue: 1.0,
        min: 0.2,
        max: 3.0,
      ),
    ],
  ),
  FilterOption(
    code: 'UPS_IDENTITY',
    displayName: 'Semitono UPS',
    description: 'Semitono azul/dorado + logo UPS',
    kind: 'HALFTONE_AND_COMPOSITION',
    parameters: [
      FilterParameterSpec(
        name: 'kernelSize',
        type: 'int',
        defaultValue: 10,
        min: 6,
        max: 24,
      ),
      FilterParameterSpec(
        name: 'intensity',
        type: 'float',
        defaultValue: 0.85,
        min: 0.0,
        max: 1.0,
      ),
    ],
  ),
  FilterOption(
    code: 'EXTRA_2',
    displayName: 'Pixel Art',
    description: 'Mosaico + paleta de 12 bits',
    kind: 'REDUCTION_AND_COLOR_QUANTIZATION',
    parameters: [
      FilterParameterSpec(
        name: 'kernelSize',
        type: 'int',
        defaultValue: 80,
        min: 32,
        max: 160,
        allowedValues: [32, 48, 64, 80, 96, 128, 160],
      ),
    ],
  ),
];

String filterShortLabel(FilterOption option) {
  return switch (option.code) {
    'ORIGINAL' => 'Original',
    'UPS_IDENTITY' => 'UPS Glam',
    'EXTRA_2' => 'Pixel Art',
    'MEDIA' => 'Suavizado',
    'NITIDEZ' => 'Nitidez',
    'LAPLACIANO' => 'Bordes',
    'EXTRA_1' => 'Neón Cyber',
    _ => option.displayName,
  };
}

IconData filterIcon(String code) {
  return switch (code) {
    'ORIGINAL' => Icons.image_outlined,
    'UPS_IDENTITY' => Icons.stars_rounded,
    'EXTRA_2' => Icons.grid_view_rounded,
    'MEDIA' => Icons.blur_on_rounded,
    'NITIDEZ' => Icons.flare_rounded,
    'LAPLACIANO' => Icons.contrast_rounded,
    'EXTRA_1' => Icons.bolt_rounded,
    _ => Icons.auto_awesome_rounded,
  };
}

String filterKernelLabel(String code) {
  return switch (code) {
    'EXTRA_1' => 'Glitch RGB',
    'MEDIA' => 'Desenfoque',
    'UPS_IDENTITY' => 'Trama',
    'EXTRA_2' => 'Resolución',
    _ => 'Tamaño',
  };
}

String filterIntensityLabel(String code) {
  return switch (code) {
    'EXTRA_1' => 'Brillo neón',
    'UPS_IDENTITY' => 'Logo UPS',
    'NITIDEZ' => 'Nitidez',
    _ => 'Intensidad',
  };
}
