"""
Capa: Application (Filter / Kernel Registry)
Responsabilidad: Fuente única de verdad de los 6 filtros CUDA: archivo .cu,
  función __global__, parámetros permitidos (rangos y valores por defecto),
  argumentos escalares extra que recibe el kernel y recursos gráficos (assets).
  Lo consumen ImageProcessorUseCase (validación + lanzamiento), el catálogo
  /internal/gpu/filters y la documentación (docs/architecture/filters.md).
Regla de Dependencia: Python puro (dataclasses, enum, typing). Prohibido
  importar PyCUDA, NumPy o FastAPI: los tipos de los argumentos se declaran como
  texto ("int32" / "float32") y el ejecutor CUDA de Infrastructure los convierte.

------------------------------------------------------------------------------
CONTRATO DE FIRMA FIJA (todos los kernels deben cumplirlo)
------------------------------------------------------------------------------
    extern "C" __global__ void <function_name>(
        const unsigned char* input,   // imagen RGB entrelazada (HWC, uint8)
        unsigned char*       output,  // mismo tamaño que input
        int width,
        int height,
        int channels,                 // siempre 3 (ImageIOAdapter normaliza a RGB)
        <kernel_args en el orden declarado en FilterSpec.kernel_args>,
        <por cada asset en FilterSpec.assets:
            const unsigned char* asset, int asset_w, int asset_h, int asset_ch>
    )

- Lanzamiento 2D: block = FilterSpec.block (por defecto 16x16x1),
  grid = (ceil(width / bx), ceil(height / by), 1). Cada hilo procesa un píxel
  (x, y) y DEBE comprobar `if (x >= width || y >= height) return;`.
- Bordes: cada kernel documenta su política (clamp / replicación por defecto).
- Para agregar o conectar un kernel solo se edita este archivo y el .cu; NO se
  toca routes.py ni ImageProcessorUseCase.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field
from enum import Enum
from typing import Callable, Dict, Mapping, Optional, Tuple, Union

from app.domain.entities import FilterParameters
from app.domain.exceptions import InvalidParametersError, UnknownFilterError

Number = Union[int, float]


class FilterKind(str, Enum):
    """Clasificación exigida por la asignación (convolución vs transformación/composición)."""

    CONVOLUTION = "CONVOLUTION"
    NONLINEAR_CONVOLUTION = "NONLINEAR_CONVOLUTION"
    CONVOLUTION_AND_COLOR_TRANSFORM = "CONVOLUTION_AND_COLOR_TRANSFORM"
    COLOR_TRANSFORM_AND_COMPOSITION = "COLOR_TRANSFORM_AND_COMPOSITION"


@dataclass(frozen=True)
class ParamSpec:
    """Parámetro que el usuario puede enviar (expuesto en /filters y validado en /process)."""

    name: str                      # "kernelSize" | "intensity"
    type: str                      # "int" | "float"
    default: Number
    minimum: Number
    maximum: Number
    allowed_values: Optional[Tuple[Number, ...]] = None
    description: str = ""


@dataclass(frozen=True)
class KernelArg:
    """Argumento escalar extra del kernel, derivado de los parámetros ya resueltos."""

    name: str
    c_type: str                    # "int32" | "float32"
    resolve: Callable[[Mapping[str, Number]], Number]


@dataclass(frozen=True)
class FilterSpec:
    code: str
    display_name: str
    kind: FilterKind
    source_file: str               # relativo a app/infrastructure/cuda/kernels/
    function_name: str
    params: Tuple[ParamSpec, ...] = ()
    kernel_args: Tuple[KernelArg, ...] = ()
    assets: Tuple[str, ...] = ()   # nombres lógicos, p. ej. "ups_logo" -> assets/ups_logo.png
    block: Tuple[int, int, int] = (16, 16, 1)
    owner: str = ""
    description: str = ""
    param_index: Dict[str, ParamSpec] = field(init=False, repr=False, compare=False)

    def __post_init__(self) -> None:
        object.__setattr__(self, "param_index", {p.name: p for p in self.params})


# ---------------------------------------------------------------------------
# Parámetros reutilizables
# ---------------------------------------------------------------------------
_ODD_SIZES = (3, 5, 7, 9, 11, 13, 15)


def _intensity(default: float, minimum: float, maximum: float, description: str) -> ParamSpec:
    return ParamSpec("intensity", "float", default, minimum, maximum, description=description)


# ---------------------------------------------------------------------------
# REGISTRO DE LOS 6 FILTROS
# ---------------------------------------------------------------------------
FILTER_REGISTRY: Dict[str, FilterSpec] = {
    spec.code: spec
    for spec in (
        # ---------------- Karen ----------------
        FilterSpec(
            code="MEDIA",
            display_name="Filtro de Media (Box Blur)",
            kind=FilterKind.CONVOLUTION,
            source_file="mean_kernel.cu",
            function_name="mean_filter_kernel",
            params=(
                ParamSpec("kernelSize", "int", 5, 3, 15, _ODD_SIZES,
                          "Tamaño impar de la ventana N x N."),
            ),
            kernel_args=(KernelArg("radius", "int32", lambda p: int(p["kernelSize"]) // 2),),
            owner="Karen",
            description="Promedio aritmético en ventana (2r+1)x(2r+1).",
        ),
        FilterSpec(
            code="NITIDEZ",
            display_name="Filtro de Nitidez (Sharpen)",
            kind=FilterKind.CONVOLUTION,
            source_file="sharpen_kernel.cu",
            function_name="sharpen_filter_kernel",
            params=(_intensity(1.0, 0.1, 5.0, "Peso del realce de altas frecuencias."),),
            kernel_args=(KernelArg("intensity", "float32", lambda p: float(p["intensity"])),),
            owner="Karen",
            description="Realce de altas frecuencias con máscara 3x3 ponderada.",
        ),
        FilterSpec(
            code="LAPLACIANO",
            display_name="Filtro Laplaciano (Bordes)",
            kind=FilterKind.CONVOLUTION,
            source_file="laplacian_kernel.cu",
            function_name="laplacian_filter_kernel",
            owner="Karen",
            description="Operador de segundo orden para detección de bordes.",
        ),
        FilterSpec(
            code="EXTRA_1",
            display_name="Filtro Sobel Gradiente 2D",
            kind=FilterKind.NONLINEAR_CONVOLUTION,
            source_file="sobel_kernel.cu",
            function_name="sobel_gradient_filter_kernel",
            params=(_intensity(1.0, 0.1, 5.0, "Escala de la magnitud del gradiente."),),
            kernel_args=(KernelArg("intensity", "float32", lambda p: float(p["intensity"])),),
            owner="Karen",
            description="Magnitud de gradiente G = sqrt(Gx^2 + Gy^2).",
        ),
        # ---------------- Andrés ----------------
        FilterSpec(
            code="UPS_IDENTITY",
            display_name="Identidad UPS (Institucional)",
            kind=FilterKind.COLOR_TRANSFORM_AND_COMPOSITION,
            source_file="ups_identity_kernel.cu",
            function_name="ups_identity_filter_kernel",
            params=(_intensity(0.85, 0.0, 1.0, "Fuerza de la mezcla duotono Azul/Oro UPS."),),
            kernel_args=(KernelArg("intensity", "float32", lambda p: float(p["intensity"])),),
            assets=("ups_logo",),
            owner="Andrés",
            description="Duotono Azul/Oro UPS + viñeta radial + composición alfa del logo.",
        ),
        FilterSpec(
            code="EXTRA_2",
            display_name="Filtro Relieve Cálido (Emboss Sepia)",
            kind=FilterKind.CONVOLUTION_AND_COLOR_TRANSFORM,
            source_file="emboss_sepia_kernel.cu",
            function_name="emboss_sepia_filter_kernel",
            params=(_intensity(1.0, 0.1, 3.0, "Profundidad del relieve direccional."),),
            kernel_args=(KernelArg("intensity", "float32", lambda p: float(p["intensity"])),),
            owner="Andrés",
            description="Emboss direccional (+128) seguido de matriz tonal sepia.",
        ),
    )
}


def _safe_echo(value: object, limit: int = 32) -> str:
    """Representación acotada y sin saltos de línea de un valor del cliente
    (evita inyección en logs y respuestas gigantes)."""
    text = repr(value)
    return text if len(text) <= limit else text[:limit] + "…"


def get_filter_spec(code: str) -> FilterSpec:
    spec = FILTER_REGISTRY.get(code) if isinstance(code, str) else None
    if spec is None:
        raise UnknownFilterError(
            f"Filtro desconocido: {_safe_echo(code)}. Permitidos: {', '.join(sorted(FILTER_REGISTRY))}."
        )
    return spec


def _coerce_number(spec: FilterSpec, p: ParamSpec, value: object) -> Number:
    # bool es subclase de int en Python: se rechaza explícitamente.
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise InvalidParametersError(f"'{p.name}' debe ser numérico.")
    if not math.isfinite(value):
        raise InvalidParametersError(f"'{p.name}' debe ser un número finito.")
    if p.type == "int" and float(value) != int(value):
        raise InvalidParametersError(f"'{p.name}' debe ser entero.")
    if not (p.minimum <= value <= p.maximum):
        raise InvalidParametersError(
            f"'{p.name}'={_safe_echo(value)} fuera de rango [{p.minimum}, {p.maximum}] para {spec.code}."
        )
    if p.allowed_values is not None and value not in p.allowed_values:
        raise InvalidParametersError(
            f"'{p.name}'={_safe_echo(value)} no permitido para {spec.code}. "
            f"Valores: {list(p.allowed_values)}."
        )
    return int(value) if p.type == "int" else float(value)


def resolve_parameters(params: FilterParameters) -> Tuple[FilterSpec, Dict[str, Number]]:
    """Valida los parámetros contra el registro y devuelve los valores efectivos.

    Rechaza parámetros que el filtro no admite (en vez de ignorarlos en silencio)
    y completa los omitidos con su valor por defecto.
    """
    spec = get_filter_spec(params.filter_type)
    provided: Dict[str, Optional[Number]] = {
        "kernelSize": params.kernel_size,
        "intensity": params.intensity,
    }

    resolved: Dict[str, Number] = {}
    for name, value in provided.items():
        if value is None:
            continue
        p = spec.param_index.get(name)
        if p is None:
            raise InvalidParametersError(f"El filtro {spec.code} no admite el parámetro '{name}'.")
        resolved[name] = _coerce_number(spec, p, value)

    for p in spec.params:
        resolved.setdefault(p.name, p.default)
    return spec, resolved


def build_kernel_args(spec: FilterSpec, resolved: Mapping[str, Number]) -> Tuple[Tuple[str, Number], ...]:
    """Argumentos escalares extra en el orden de la firma, como pares (c_type, valor)."""
    return tuple((arg.c_type, arg.resolve(resolved)) for arg in spec.kernel_args)


def describe_catalog() -> list:
    """Catálogo serializable para GET /internal/gpu/filters (y /processing/filters)."""
    return [
        {
            "code": s.code,
            "displayName": s.display_name,
            "description": s.description,
            "kind": s.kind.value,
            "parameters": [
                {
                    "name": p.name,
                    "type": p.type,
                    "default": p.default,
                    "min": p.minimum,
                    "max": p.maximum,
                    "allowedValues": list(p.allowed_values) if p.allowed_values else None,
                    "description": p.description,
                }
                for p in s.params
            ],
        }
        for s in FILTER_REGISTRY.values()
    ]
