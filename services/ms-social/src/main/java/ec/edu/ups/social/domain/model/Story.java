package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.UUID;

/**
 * Capa: Domain (Entity / Value Record)
 * Responsabilidad: Historia efímera de 24 horas separada de las publicaciones del feed.
 */
public record Story(
        UUID id,
        UUID userId,
        String authorUsername,
        String authorAvatarUrl,
        UUID processingRequestId,
        String imageUrl,
        String caption,
        OffsetDateTime createdAt,
        OffsetDateTime expiresAt
) {
}
