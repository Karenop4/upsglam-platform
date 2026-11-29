package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.UUID;

/**
 * Capa: Domain (Entity / Value Record)
 * Responsabilidad: Comentario en una publicación con datos básicos del autor.
 */
public record Comment(
        UUID id,
        UUID postId,
        UUID userId,
        String authorUsername,
        String authorAvatarUrl,
        String content,
        OffsetDateTime createdAt
) {
}
