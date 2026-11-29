package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.UUID;

/**
 * Capa: Domain (Entity / Value Record)
 * Responsabilidad: Publicación social enriquecida con metadatos del autor y
 *   contadores de interacción para el feed. Java puro, cero Spring.
 */
public record Post(
        UUID id,
        UUID userId,
        String authorUsername,
        String authorAvatarUrl,
        UUID processingRequestId,
        String imageUrl,
        String caption,
        long likesCount,
        long commentsCount,
        boolean likedByMe,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt
) {
}
