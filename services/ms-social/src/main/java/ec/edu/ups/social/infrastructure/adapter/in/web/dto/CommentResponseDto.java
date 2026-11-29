package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.Comment;
import java.time.OffsetDateTime;
import java.util.UUID;

public record CommentResponseDto(
        UUID id,
        UUID postId,
        UUID userId,
        String authorUsername,
        String authorAvatarUrl,
        String content,
        OffsetDateTime createdAt
) {
    public static CommentResponseDto fromDomain(Comment comment) {
        return new CommentResponseDto(
                comment.id(),
                comment.postId(),
                comment.userId(),
                comment.authorUsername(),
                comment.authorAvatarUrl(),
                comment.content(),
                comment.createdAt()
        );
    }
}
