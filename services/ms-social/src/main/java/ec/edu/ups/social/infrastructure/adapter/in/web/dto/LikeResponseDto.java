package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.Like;
import java.time.OffsetDateTime;
import java.util.UUID;

public record LikeResponseDto(
        UUID postId,
        UUID userId,
        OffsetDateTime createdAt
) {
    public static LikeResponseDto fromDomain(Like like) {
        return new LikeResponseDto(like.postId(), like.userId(), like.createdAt());
    }
}
