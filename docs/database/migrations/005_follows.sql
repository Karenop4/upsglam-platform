-- =============================================================================
-- Capa: Infrastructure (Persistence / Database Migration - Follows)
-- Responsabilidad: Sistema de seguidores (`public.follows`) escalable con:
--   - Clave primaria compuesta (evita duplicados) y CHECK (no auto-seguirse).
--   - Índices compuestos para consultas paginadas de seguidores/seguidos.
--   - Contadores desnormalizados O(1) en `public.profiles` (`followers_count`,
--     `following_count`) mantenidos atómicamente por trigger PostgreSQL.
--   - Política RLS de `public.stories` restringida a historias propias y de
--     usuarios seguidos, manteniendo `public.posts` global para todos.
-- Regla de Dependencia: Ejecutar después de 004_stories.sql. Idempotente.
-- =============================================================================

-- 1. Tabla relacional de seguidores
CREATE TABLE IF NOT EXISTS public.follows (
    follower_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    following_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (follower_id, following_id),
    CONSTRAINT chk_follows_no_self CHECK (follower_id <> following_id)
);

CREATE INDEX IF NOT EXISTS idx_follows_following_created
    ON public.follows (following_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_follows_follower_created
    ON public.follows (follower_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_stories_user_expires
    ON public.stories (user_id, expires_at DESC);

-- 2. Contadores O(1) en public.profiles
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS followers_count INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS following_count INTEGER NOT NULL DEFAULT 0;

CREATE OR REPLACE FUNCTION public.update_follow_counters()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE public.profiles
           SET followers_count = followers_count + 1
         WHERE id = NEW.following_id;

        UPDATE public.profiles
           SET following_count = following_count + 1
         WHERE id = NEW.follower_id;
        RETURN NEW;
    ELSIF TG_OP = 'DELETE' THEN
        UPDATE public.profiles
           SET followers_count = GREATEST(followers_count - 1, 0)
         WHERE id = OLD.following_id;

        UPDATE public.profiles
           SET following_count = GREATEST(following_count - 1, 0)
         WHERE id = OLD.follower_id;
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS trg_follows_counters ON public.follows;
CREATE TRIGGER trg_follows_counters
    AFTER INSERT OR DELETE ON public.follows
    FOR EACH ROW EXECUTE FUNCTION public.update_follow_counters();

-- 3. Seguridad RLS en public.follows
ALTER TABLE public.follows ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "follows_select_authenticated" ON public.follows;
CREATE POLICY "follows_select_authenticated" ON public.follows
    FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "follows_insert_owner" ON public.follows;
CREATE POLICY "follows_insert_owner" ON public.follows
    FOR INSERT TO authenticated WITH CHECK (auth.uid() = follower_id);

DROP POLICY IF EXISTS "follows_delete_owner" ON public.follows;
CREATE POLICY "follows_delete_owner" ON public.follows
    FOR DELETE TO authenticated USING (auth.uid() = follower_id);

-- 4. Historias visibles solo si son propias o de usuarios a los que sigues
DROP POLICY IF EXISTS "stories_select_authenticated" ON public.stories;
CREATE POLICY "stories_select_authenticated" ON public.stories
    FOR SELECT TO authenticated
    USING (
        expires_at > NOW()
        AND (
            user_id = auth.uid()
            OR EXISTS (
                SELECT 1 FROM public.follows f
                WHERE f.follower_id = auth.uid()
                  AND f.following_id = stories.user_id
            )
        )
    );

-- 5. Realtime para follows
DO $$
BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.follows;
EXCEPTION WHEN duplicate_object THEN
    NULL;
END $$;
