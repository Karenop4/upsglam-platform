package ec.edu.ups.social.domain.model;

import java.time.OffsetDateTime;
import java.util.UUID;

/**
 * Capa: Domain (Entity / Value Record)
 * Responsabilidad: Perfil público de usuario en UPSGlam. Java puro, cero Spring.
 */
public record UserProfile(
        UUID id,
        String username,
        String bio,
        String avatarUrl,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt
) {
}
