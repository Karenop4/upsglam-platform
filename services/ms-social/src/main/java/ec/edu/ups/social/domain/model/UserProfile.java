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
        int followersCount,
        int followingCount,
        boolean followedByMe,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt
) {
    public UserProfile withFollowedByMe(boolean followed) {
        return new UserProfile(
                id,
                username,
                bio,
                avatarUrl,
                followersCount,
                followingCount,
                followed,
                createdAt,
                updatedAt
        );
    }
}
