-- =============================================================================
-- Capa: Infrastructure (Persistence / Processing History)
-- Responsabilidad: Completar el historial de procesamiento según el contrato de
--   docs/architecture/openapi.yaml (ProcessingJob / GpuMetrics):
--   - processing_requests.parameters: parámetros EFECTIVOS enviados al kernel
--     (la asignación exige correspondencia usuario/solicitud/imagen/parámetros/
--     resultado).
--   - processing_requests.error_code: código de error estable
--     (ProcessingErrorCode) para distinguir rechazos 429 de fallos GPU en el
--     análisis de carga.
--   - gpu_metrics.transfer_time_ms / queue_wait_ms: separar cómputo,
--     transferencias y espera en cola al explicar cuellos de botella.
-- Regla de Dependencia: Se ejecuta después de 002_restrict_processing_updates.sql.
--   Solo agrega columnas (idempotente); no modifica datos existentes.
-- =============================================================================

ALTER TABLE public.processing_requests
    ADD COLUMN IF NOT EXISTS parameters JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS error_code VARCHAR(40);

ALTER TABLE public.gpu_metrics
    ADD COLUMN IF NOT EXISTS transfer_time_ms DOUBLE PRECISION,
    ADD COLUMN IF NOT EXISTS queue_wait_ms DOUBLE PRECISION;

-- Historial del usuario ordenado por fecha (GET /processing/history).
CREATE INDEX IF NOT EXISTS idx_processing_requests_user_created
    ON public.processing_requests (user_id, created_at DESC);
