package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.Post;
import java.time.OffsetDateTime;
import java.util.UUID;

public record PostResponseDto(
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
    public static PostResponseDto fromDomain(Post post) {
        return new PostResponseDto(
                post.id(),
                post.userId(),
                post.authorUsername(),
                post.authorAvatarUrl(),
                post.processingRequestId(),
                post.imageUrl(),
                post.caption(),
                post.likesCount(),
                post.commentsCount(),
                post.likedByMe(),
                post.createdAt(),
                post.updatedAt()
        );
    }
}
