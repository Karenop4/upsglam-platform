/// Capa: Domain (Feature: studio - Entities)
/// Responsabilidad: Definición de filtros CUDA y sus parámetros permitidos
///   (obtenidos dinámicamente desde GET /api/v1/processing/filters).
class FilterParameterSpec {
  final String name; // "kernelSize" | "intensity"
  final String type; // "int" | "float"
  final double defaultValue;
  final double min;
  final double max;
  final List<double>? allowedValues;
  final String description;

  const FilterParameterSpec({
    required this.name,
    required this.type,
    required this.defaultValue,
    required this.min,
    required this.max,
    this.allowedValues,
    this.description = '',
  });
}

class FilterOption {
  final String code;
  final String displayName;
  final String description;
  final String kind;
  final List<FilterParameterSpec> parameters;

  const FilterOption({
    required this.code,
    required this.displayName,
    required this.description,
    required this.kind,
    this.parameters = const [],
  });

  FilterParameterSpec? parameterByName(String name) {
    for (final p in parameters) {
      if (p.name == name) return p;
    }
    return null;
  }
}
