-- =============================================================================
-- Capa: Infrastructure (Persistence / Database Migration - Stories 24h)
-- Responsabilidad: Tabla `public.stories` separada de `public.posts` para
--   historias efímeras de 24 horas con políticas explícitas de RLS y Realtime.
--   Numerada secuencialmente después de 003_processing_history_hardening.sql.
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.stories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    processing_request_id UUID REFERENCES public.processing_requests(id) ON DELETE SET NULL,
    image_url TEXT NOT NULL,
    caption TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '24 hours')
);

CREATE INDEX IF NOT EXISTS idx_stories_expires_at ON public.stories (expires_at DESC);
CREATE INDEX IF NOT EXISTS idx_stories_user_id ON public.stories (user_id);

ALTER TABLE public.stories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "stories_select_authenticated" ON public.stories;
CREATE POLICY "stories_select_authenticated" ON public.stories
    FOR SELECT TO authenticated USING (expires_at > NOW());

DROP POLICY IF EXISTS "stories_insert_owner" ON public.stories;
CREATE POLICY "stories_insert_owner" ON public.stories
    FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "stories_delete_owner" ON public.stories;
CREATE POLICY "stories_delete_owner" ON public.stories
    FOR DELETE TO authenticated USING (auth.uid() = user_id);

-- Garantiza políticas RLS de Storage en `upsglam-images` para posts, stories y avatars
DROP POLICY IF EXISTS "storage_authenticated_upload" ON storage.objects;
CREATE POLICY "storage_authenticated_upload" ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'upsglam-images' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "storage_authenticated_update" ON storage.objects;
CREATE POLICY "storage_authenticated_update" ON storage.objects
    FOR UPDATE TO authenticated
    USING (bucket_id = 'upsglam-images' AND (storage.foldername(name))[1] = auth.uid()::text)
    WITH CHECK (bucket_id = 'upsglam-images' AND (storage.foldername(name))[1] = auth.uid()::text);

DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.stories;
EXCEPTION WHEN duplicate_object THEN
    NULL;
END $$;
