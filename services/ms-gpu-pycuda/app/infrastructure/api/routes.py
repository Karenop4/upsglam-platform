"""
Capa: Infrastructure (Inbound HTTP API Adapter)
Responsabilidad: Endpoints FastAPI internos (/process, /filters, /results/{id},
  /health y /health/gpu) según docs/architecture/openapi.yaml, con validación
  estricta de cabeceras y parámetros y traducción de errores de dominio a HTTP.
Regla de Dependencia: Puede importar FastAPI, el caso de uso
  ImageProcessorUseCase, CudaContextManager y las excepciones de Domain para
  mapearlas a códigos HTTP. Tiene prohibido invocar kernels CUDA directamente
  sin pasar por ImageProcessorUseCase.
"""
from __future__ import annotations

import logging
from typing import Optional

from fastapi import APIRouter, FastAPI, File, Form, Header, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response

from app.application.filter_registry import FILTER_REGISTRY, describe_catalog
from app.domain.entities import FilterParameters
from app.domain.exceptions import DomainError, GpuProcessingError, InvalidParametersError
from app.domain.validators import validate_file_size, validate_request_id

log = logging.getLogger("upsglam.gpu")
router = APIRouter()

HTTP_STATUS = {
    "INVALID_IMAGE": 400,
    "IMAGE_TOO_LARGE_DIMENSIONS": 400,
    "UNKNOWN_FILTER": 400,
    "INVALID_PARAMETERS": 400,
    "IMAGE_TOO_LARGE_BYTES": 413,
    "RESULT_NOT_FOUND": 404,
    "GPU_QUEUE_FULL": 429,
    "GPU_UNAVAILABLE": 503,
    "GPU_QUEUE_TIMEOUT": 503,
    "GPU_PROCESSING_FAILED": 500,
}
RETRY_AFTER_SECONDS = "2"


def _container(request: Request):
    return request.app.state.container


def _parse_optional_number(name: str, raw: Optional[str], kind: type):
    if raw is None or raw.strip() == "":
        return None
    try:
        return kind(raw.strip())
    except ValueError:
        raise InvalidParametersError(f"'{name}' debe ser {'entero' if kind is int else 'numérico'}.") from None


def _error_body(request: Request, error_code: str, message: str, exc: Optional[Exception] = None) -> dict:
    metrics = getattr(exc, "metrics", None) if isinstance(exc, GpuProcessingError) else None
    return {
        "requestId": getattr(request.state, "request_id", None),
        "status": "FAILED",
        "errorCode": error_code,
        "message": message,
        "metricsAvailable": metrics is not None,
        "gpuMetrics": metrics.to_dict() if metrics is not None else None,
    }


# --------------------------------------------------------------------- health
@router.get("/health")
async def health_check(request: Request) -> JSONResponse:
    c = _container(request)
    if not c.context.available or c.executor.corrupted:
        return JSONResponse(status_code=503, content={
            "status": "DOWN", "gpuRequired": True,
            "error": c.executor.corrupted or c.context.error,
        })
    return JSONResponse({"status": "UP", "gpuRequired": True, "device": c.context.device_name})


@router.get("/health/gpu")
async def gpu_detailed_health_check(request: Request) -> JSONResponse:
    c = _container(request)
    body = c.context.diagnostics()
    body["filters"] = c.executor.filter_status(FILTER_REGISTRY.values())
    body["concurrency"] = c.concurrency.snapshot()
    body["tempResults"] = c.store.snapshot()
    if c.executor.corrupted:
        body["status"] = "DOWN"
        body["error"] = c.executor.corrupted
    return JSONResponse(status_code=200 if body["status"] == "UP" else 503, content=body)


# -------------------------------------------------------------------- filtros
@router.get("/filters")
async def list_filters() -> list:
    return describe_catalog()


# ---------------------------------------------------------------- procesamiento
@router.post("/process")
async def process_image_on_gpu(
    request: Request,
    image: UploadFile = File(...),
    filterCode: str = Form(...),
    kernelSize: Optional[str] = Form(None),
    intensity: Optional[str] = Form(None),
    x_request_id: str = Header(..., alias="X-Request-Id"),
    x_user_id: str = Header(..., alias="X-User-Id"),
) -> dict:
    request_id = validate_request_id(x_request_id, "X-Request-Id")
    request.state.request_id = request_id
    user_id = validate_request_id(x_user_id, "X-User-Id")

    c = _container(request)
    c.context.ensure_available()
    params = FilterParameters(
        filter_type=filterCode.strip(),
        kernel_size=_parse_optional_number("kernelSize", kernelSize, int),
        intensity=_parse_optional_number("intensity", intensity, float),
    )
    c.usecase.prepare(params)  # 400 inmediato antes de leer el archivo completo

    raw = await image.read(c.settings.max_file_bytes + 1)
    validate_file_size(len(raw), c.settings.max_file_bytes)

    outcome = await c.usecase.process(request_id, user_id, raw, params)
    return {
        "requestId": outcome.request_id,
        "status": "COMPLETED",
        "filterCode": outcome.filter_code,
        "parameters": outcome.parameters,
        "gpuMetrics": outcome.metrics.to_dict(),
        "result": {
            "contentType": outcome.content_type,
            "width": outcome.width,
            "height": outcome.height,
            "sizeBytes": outcome.size_bytes,
            "downloadPath": f"/internal/gpu/results/{outcome.request_id}",
        },
    }


@router.get("/results/{request_id}")
async def get_result(request: Request, request_id: str) -> Response:
    rid = validate_request_id(request_id, "requestId")
    request.state.request_id = rid
    data, content_type = _container(request).store.get(rid)
    return Response(content=data, media_type=content_type, headers={"Cache-Control": "no-store"})


@router.delete("/results/{request_id}", status_code=204)
async def delete_result(request: Request, request_id: str) -> Response:
    rid = validate_request_id(request_id, "requestId")
    _container(request).store.delete(rid)
    return Response(status_code=204)


# ----------------------------------------------------------- manejo de errores
def register_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(DomainError)
    async def domain_error_handler(request: Request, exc: DomainError) -> JSONResponse:
        status = HTTP_STATUS.get(exc.error_code, 500)
        headers = {"Retry-After": RETRY_AFTER_SECONDS} if status == 429 else None
        return JSONResponse(status_code=status, content=_error_body(request, exc.error_code, str(exc), exc),
                            headers=headers)

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
        fields = sorted({str(e.get("loc", ["?"])[-1]) for e in exc.errors()})
        message = f"Solicitud inválida; revise los campos: {', '.join(fields)}."
        return JSONResponse(status_code=400, content=_error_body(request, "INVALID_PARAMETERS", message))

    @app.exception_handler(Exception)
    async def unexpected_error_handler(request: Request, exc: Exception) -> JSONResponse:
        log.exception("UNEXPECTED_ERROR path=%s", request.url.path)
        return JSONResponse(status_code=500, content=_error_body(
            request, "GPU_PROCESSING_FAILED", "Error interno del servicio GPU."))
