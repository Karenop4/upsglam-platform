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
    REDUCTION_AND_COLOR_QUANTIZATION = "REDUCTION_AND_COLOR_QUANTIZATION"
    HALFTONE_AND_COMPOSITION = "HALFTONE_AND_COMPOSITION"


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
    # Opcional: grid que depende de los parámetros y del tamaño de la imagen
    # (p. ej. un bloque por celda en EXTRA_2). Firma: (params, width, height).
    # Si es None: grid = (ceil(W/bx), ceil(H/by), 1), un hilo por píxel.
    grid_for: Optional[Callable[[Mapping[str, Number], int, int], Tuple[int, int, int]]] = None
    owner: str = ""
    description: str = ""
    param_index: Dict[str, ParamSpec] = field(init=False, repr=False, compare=False)

    def __post_init__(self) -> None:
        object.__setattr__(self, "param_index", {p.name: p for p in self.params})
        if self.block[0] * self.block[1] * self.block[2] > 1024:
            raise ValueError(f"Bloque {self.block} de {self.code} excede 1024 hilos.")



# ---------------------------------------------------------------------------
# Parámetros reutilizables
# ---------------------------------------------------------------------------
_ODD_SIZES = (3, 5, 7, 9, 11, 13, 15)


def _intensity(default: float, minimum: float, maximum: float, description: str) -> ParamSpec:
    return ParamSpec("intensity", "float", default, minimum, maximum, description=description)


def pixel_art_cell_size(cells_long_side: int, width: int, height: int) -> int:
    """Lado S de la celda de EXTRA_2 (misma fórmula entera que pixel_art_kernel.cu)."""
    return (max(width, height) + cells_long_side - 1) // cells_long_side


def _pixel_art_grid(cells_long_side: int, width: int, height: int) -> Tuple[int, int, int]:
    s = pixel_art_cell_size(cells_long_side, width, height)
    return ((width + s - 1) // s, (height + s - 1) // s, 1)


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
            params=(_intensity(1.0, 0.2, 3.0, "Intensidad del trazo de los bordes."),),
            kernel_args=(KernelArg("intensity", "float32", lambda p: float(p["intensity"])),),
            owner="Karen",
            description="Operador de segundo orden para detección de bordes.",
        ),
        FilterSpec(
            code="EXTRA_1",
            display_name="Neón Cyber (Glitch RGB)",
            kind=FilterKind.NONLINEAR_CONVOLUTION,
            source_file="cyber_neon_kernel.cu",
            function_name="cyber_neon_filter_kernel",
            params=(
                ParamSpec("kernelSize", "int", 10, 2, 30,
                          description="Desplazamiento cromático RGB en píxeles (efecto 3D glitch)."),
                _intensity(1.0, 0.2, 3.0, "Intensidad del brillo neón cian/magenta en los contornos."),
            ),
            kernel_args=(
                KernelArg("shift_px", "int32", lambda p: int(p["kernelSize"])),
                KernelArg("intensity", "float32", lambda p: float(p["intensity"])),
            ),
            owner="Karen",
            description="Aberración cromática RGB + estética synthwave + contornos neón cian/magenta con Sobel 2D.",
        ),
        # ---------------- Andrés ----------------
        FilterSpec(
            code="UPS_IDENTITY",
            display_name="Semitono UPS (Institucional)",
            kind=FilterKind.HALFTONE_AND_COMPOSITION,
            source_file="ups_identity_kernel.cu",
            function_name="ups_identity_filter_kernel",
            params=(
                ParamSpec("kernelSize", "int", 10, 6, 24,
                          description="Tamaño en píxeles de la celda del semitono (grilla a 45°)."),
                _intensity(0.85, 0.0, 1.0, "Opacidad de la placa institucional con el logo UPS."),
            ),
            kernel_args=(
                KernelArg("cell_size", "int32", lambda p: int(p["kernelSize"])),
                KernelArg("logo_opacity", "float32", lambda p: float(p["intensity"])),
            ),
            assets=("ups_logo",),
            owner="Andrés",
            description="Puntos de semitono azul UPS sobre papel dorado + placa con el logo UPS.",
        ),
        FilterSpec(
            code="EXTRA_2",
            display_name="Pixel Art (Mosaico)",
            kind=FilterKind.REDUCTION_AND_COLOR_QUANTIZATION,
            source_file="pixel_art_kernel.cu",
            function_name="pixel_art_filter_kernel",
            params=(
                ParamSpec("kernelSize", "int", 80, 32, 160, (32, 48, 64, 80, 96, 128, 160),
                          "Resolución del pixel art: número de bloques en el lado largo de la imagen."),
            ),
            kernel_args=(KernelArg("cells_long_side", "int32", lambda p: int(p["kernelSize"])),),
            # Un bloque CUDA (16x16 hilos) por celda de S x S, S = ceil(max(W,H)/N).
            grid_for=lambda p, w, h: _pixel_art_grid(int(p["kernelSize"]), w, h),
            owner="Andrés",
            description="Promedio por celda (reducción en memoria compartida) + paleta de 12 bits (16 niveles por canal).",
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


def build_launch(spec: FilterSpec, resolved: Mapping[str, Number]) -> "LaunchConfig":
    """Argumentos extra, bloque y cálculo de grid para un lanzamiento concreto."""
    params = dict(resolved)
    grid_for = (lambda w, h: spec.grid_for(params, w, h)) if spec.grid_for else None
    return LaunchConfig(build_kernel_args(spec, resolved), spec.block, grid_for)


@dataclass(frozen=True)
class LaunchConfig:
    kernel_args: Tuple[Tuple[str, Number], ...]
    block: Tuple[int, int, int]
    grid_for: Optional[Callable[[int, int], Tuple[int, int, int]]] = None

    def grid(self, width: int, height: int) -> Tuple[int, int, int]:
        if self.grid_for is not None:
            return self.grid_for(width, height)
        bx, by, _ = self.block
        return ((width + bx - 1) // bx, (height + by - 1) // by, 1)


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
