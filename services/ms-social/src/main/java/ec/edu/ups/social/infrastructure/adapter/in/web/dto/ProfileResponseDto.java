package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.UserProfile;
import java.time.OffsetDateTime;
import java.util.UUID;

public record ProfileResponseDto(
        UUID id,
        String username,
        String bio,
        String avatarUrl,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt
) {
    public static ProfileResponseDto fromDomain(UserProfile profile) {
        return new ProfileResponseDto(
                profile.id(),
                profile.username(),
                profile.bio(),
                profile.avatarUrl(),
                profile.createdAt(),
                profile.updatedAt()
        );
    }
}
