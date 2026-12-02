package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.Story;
import java.time.OffsetDateTime;
import java.util.UUID;

public record StoryResponseDto(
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
    public static StoryResponseDto fromDomain(Story story) {
        return new StoryResponseDto(
                story.id(),
                story.userId(),
                story.authorUsername(),
                story.authorAvatarUrl(),
                story.processingRequestId(),
                story.imageUrl(),
                story.caption(),
                story.createdAt(),
                story.expiresAt()
        );
    }
}
