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
--   - Endurecimiento de permisos del historial (ver sección final):
--     * Solo ms-processing (service_role, no sujeto a RLS) crea
--       processing_requests: un usuario no puede fabricar historial COMPLETED.
--     * gpu_metrics solo visible para el dueño o si la solicitud está publicada.
--     * Bucket PRIVADO upsglam-originals para las imágenes originales; los
--       usuarios solo pueden leer su carpeta {uid}/ (vía URL firmada) y no pueden
--       escribir ni borrar: solo ms-processing sube. Los resultados procesados
--       siguen en el bucket público upsglam-images ({uid}/processed/{jobId}.png)
--       porque están pensados para compartirse en publicaciones.
-- Regla de Dependencia: Se ejecuta después de 002_restrict_processing_updates.sql.
--   Idempotente; no modifica ni borra datos existentes.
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

-- =============================================================================
-- ENDURECIMIENTO DE PERMISOS DEL HISTORIAL DE PROCESAMIENTO
-- =============================================================================

-- Las solicitudes solo las crea ms-processing con service_role.
DROP POLICY IF EXISTS "processing_requests_insert_owner" ON public.processing_requests;

-- Métricas GPU: dueño de la solicitud o solicitud asociada a una publicación.
DROP POLICY IF EXISTS "gpu_metrics_select_authenticated" ON public.gpu_metrics;
DROP POLICY IF EXISTS "gpu_metrics_select_owner_or_published" ON public.gpu_metrics;
CREATE POLICY "gpu_metrics_select_owner_or_published" ON public.gpu_metrics
    FOR SELECT TO authenticated USING (
        EXISTS (
            SELECT 1 FROM public.processing_requests pr
            WHERE pr.id = gpu_metrics.processing_request_id
              AND pr.user_id = auth.uid()
        )
        OR EXISTS (
            SELECT 1 FROM public.posts p
            WHERE p.processing_request_id = gpu_metrics.processing_request_id
        )
    );

-- Bucket privado para originales (sin políticas de INSERT/UPDATE/DELETE para
-- authenticated => solo service_role escribe).
INSERT INTO storage.buckets (id, name, public)
VALUES ('upsglam-originals', 'upsglam-originals', false)
ON CONFLICT (id) DO UPDATE SET public = false;

DROP POLICY IF EXISTS "originals_owner_read" ON storage.objects;
CREATE POLICY "originals_owner_read" ON storage.objects
    FOR SELECT TO authenticated
    USING (bucket_id = 'upsglam-originals' AND (storage.foldername(name))[1] = auth.uid()::text);
