-- =============================================================================
-- Migración 006: reacciones con emoji a historias de 24 h
-- Capa: Infrastructure (Persistencia)
-- Responsabilidad:
--   - Tabla story_reactions: como máximo una reacción por usuario e historia
--     (reaccionar de nuevo la reemplaza mediante upsert).
--   - Catálogo cerrado de emojis (mismo que StoryReaction.CATALOG en ms-social
--     y que la app móvil).
--   - RLS: cada usuario solo crea, cambia o borra su propia reacción, nunca en
--     su propia historia ni en historias vencidas. La reacción la ven solo quien
--     reaccionó y el autor de la historia.
-- Idempotente: puede ejecutarse más de una vez.
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.story_reactions (
    story_id   UUID NOT NULL REFERENCES public.stories(id) ON DELETE CASCADE,
    user_id    UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    emoji      VARCHAR(16) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (story_id, user_id),
    CONSTRAINT chk_story_reactions_emoji
        CHECK (emoji IN ('❤️', '😂', '😮', '😢', '😡', '👏', '🔥', '😍'))
);

CREATE INDEX IF NOT EXISTS idx_story_reactions_story_id ON public.story_reactions (story_id);

ALTER TABLE public.story_reactions ENABLE ROW LEVEL SECURITY;

-- Lectura: quien reaccionó, o el autor de la historia.
DROP POLICY IF EXISTS "story_reactions_select_reactor_or_author" ON public.story_reactions;
CREATE POLICY "story_reactions_select_reactor_or_author" ON public.story_reactions
    FOR SELECT TO authenticated USING (
        auth.uid() = user_id
        OR EXISTS (
            SELECT 1 FROM public.stories s
            WHERE s.id = story_reactions.story_id
              AND s.user_id = auth.uid()
        )
    );

-- Escritura: solo la propia reacción, en historias ajenas y vigentes.
DROP POLICY IF EXISTS "story_reactions_insert_own" ON public.story_reactions;
CREATE POLICY "story_reactions_insert_own" ON public.story_reactions
    FOR INSERT TO authenticated WITH CHECK (
        auth.uid() = user_id
        AND EXISTS (
            SELECT 1 FROM public.stories s
            WHERE s.id = story_reactions.story_id
              AND s.user_id <> auth.uid()
              AND s.expires_at > NOW()
        )
    );

-- El upsert (cambiar de emoji) requiere también UPDATE sobre la fila propia.
DROP POLICY IF EXISTS "story_reactions_update_own" ON public.story_reactions;
CREATE POLICY "story_reactions_update_own" ON public.story_reactions
    FOR UPDATE TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (
        auth.uid() = user_id
        AND EXISTS (
            SELECT 1 FROM public.stories s
            WHERE s.id = story_reactions.story_id
              AND s.user_id <> auth.uid()
              AND s.expires_at > NOW()
        )
    );

DROP POLICY IF EXISTS "story_reactions_delete_own" ON public.story_reactions;
CREATE POLICY "story_reactions_delete_own" ON public.story_reactions
    FOR DELETE TO authenticated USING (auth.uid() = user_id);
