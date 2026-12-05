package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

/**
 * Capa: Domain (Model - Reacción a una historia)
 * Responsabilidad: Reacción con emoji de un usuario a una historia de 24 h.
 *   Un usuario tiene como máximo una reacción por historia; reaccionar de nuevo
 *   la reemplaza. El catálogo cerrado coincide con el CHECK de la migración
 *   006_story_reactions.sql y con la app.
 */
public record StoryReaction(
        UUID userId,
        String username,
        String avatarUrl,
        String emoji,
        OffsetDateTime createdAt
) {

    /** Catálogo de reacciones permitidas (mismo orden que en la app). */
    public static final List<String> CATALOG = List.of("❤️", "😂", "😮", "😢", "😡", "👏", "🔥", "😍");

    public static boolean isAllowed(String emoji) {
        return emoji != null && CATALOG.contains(emoji);
    }
}
