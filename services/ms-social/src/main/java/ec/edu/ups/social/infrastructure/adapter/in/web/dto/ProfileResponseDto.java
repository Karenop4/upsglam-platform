package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.UserProfile;
import java.time.OffsetDateTime;
import java.util.UUID;

public record ProfileResponseDto(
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
    public static ProfileResponseDto fromDomain(UserProfile profile) {
        return new ProfileResponseDto(
                profile.id(),
                profile.username(),
                profile.bio(),
                profile.avatarUrl(),
                profile.followersCount(),
                profile.followingCount(),
                profile.followedByMe(),
                profile.createdAt(),
                profile.updatedAt()
        );
    }
}
