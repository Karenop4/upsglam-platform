"""
Capa: Testing (Unit)
Responsabilidad: Verificar el registro de filtros y el contrato de firma fija
  de los kernels sin necesitar GPU (Python puro + lectura de los .cu).
Ejecución: desde services/ms-gpu-pycuda -> python -m unittest discover -s tests
"""
import re
import unittest
from pathlib import Path

from app.application.filter_registry import (
    FILTER_REGISTRY,
    build_kernel_args,
    describe_catalog,
    resolve_parameters,
)
from app.domain.entities import FilterParameters
from app.domain.exceptions import InvalidParametersError, UnknownFilterError

KERNELS_DIR = Path(__file__).resolve().parents[1] / "app" / "infrastructure" / "cuda" / "kernels"
FIXED_PREFIX = ["const unsigned char*", "unsigned char*", "int", "int", "int"]
C_TYPES = {"int32": "int", "float32": "float"}


def _kernel_param_types(source: str, function_name: str) -> list:
    match = re.search(rf"__global__\s+void\s+{function_name}\s*\(([^)]*)\)", source)
    assert match, f"No se encontró {function_name}"
    params = [p.strip() for p in match.group(1).split(",") if p.strip()]
    return [re.sub(r"\s+\w+$", "", p).replace(" *", "*").strip() for p in params]


class FilterRegistryTest(unittest.TestCase):
    def test_six_filters_registered(self):
        self.assertEqual(
            set(FILTER_REGISTRY),
            {"MEDIA", "NITIDEZ", "LAPLACIANO", "UPS_IDENTITY", "EXTRA_1", "EXTRA_2"},
        )

    def test_every_kernel_matches_fixed_signature(self):
        for spec in FILTER_REGISTRY.values():
            with self.subTest(filter=spec.code):
                source = (KERNELS_DIR / spec.source_file).read_text(encoding="utf-8")
                types = _kernel_param_types(source, spec.function_name)
                expected = FIXED_PREFIX + [C_TYPES[a.c_type] for a in spec.kernel_args]
                for _ in spec.assets:
                    expected += ["const unsigned char*", "int", "int", "int"]
                self.assertEqual(types, expected)

    def test_defaults_are_applied(self):
        spec, resolved = resolve_parameters(FilterParameters("MEDIA"))
        self.assertEqual(resolved, {"kernelSize": 5})
        self.assertEqual(build_kernel_args(spec, resolved), (("int32", 2),))

    def test_valid_explicit_parameters(self):
        spec, resolved = resolve_parameters(FilterParameters("NITIDEZ", intensity=2.5))
        self.assertEqual(build_kernel_args(spec, resolved), (("float32", 2.5),))

    def test_rejects_unknown_filter(self):
        for code in ("BLUR_MAGICO", "", None, "media", "X\nFAKE LOG LINE" * 50):
            with self.subTest(code=code), self.assertRaises(UnknownFilterError) as ctx:
                resolve_parameters(FilterParameters(code))
            self.assertLess(len(str(ctx.exception)), 200)
            self.assertNotIn("\n", str(ctx.exception))

    def test_rejects_unsupported_parameter(self):
        with self.assertRaises(InvalidParametersError):
            resolve_parameters(FilterParameters("LAPLACIANO", intensity=1.0))

    def test_rejects_out_of_range_and_even_sizes(self):
        for bad in (FilterParameters("MEDIA", kernel_size=4),
                    FilterParameters("MEDIA", kernel_size=99),
                    FilterParameters("MEDIA", kernel_size=5.5),
                    FilterParameters("MEDIA", kernel_size=float("inf")),
                    FilterParameters("MEDIA", kernel_size=True),
                    FilterParameters("MEDIA", kernel_size="5"),
                    FilterParameters("NITIDEZ", intensity=float("nan")),
                    FilterParameters("NITIDEZ", intensity=float("-inf")),
                    FilterParameters("UPS_IDENTITY", intensity=1.5)):
            with self.subTest(params=bad), self.assertRaises(InvalidParametersError):
                resolve_parameters(bad)

    def test_catalog_is_serializable(self):
        catalog = describe_catalog()
        self.assertEqual(len(catalog), 6)
        media = next(c for c in catalog if c["code"] == "MEDIA")
        self.assertEqual(media["parameters"][0]["allowedValues"], [3, 5, 7, 9, 11, 13, 15])


if __name__ == "__main__":
    unittest.main()
