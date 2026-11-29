package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.UUID;

/**
 * Capa: Domain (Entity / Value Record)
 * Responsabilidad: Reacción (like) única por combinación (postId, userId).
 */
public record Like(
        UUID postId,
        UUID userId,
        OffsetDateTime createdAt
) {
}
