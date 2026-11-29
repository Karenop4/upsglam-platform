package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.Comment;
import java.time.OffsetDateTime;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestCommentDto(
        UUID id,
        @JsonProperty("post_id") UUID postId,
        @JsonProperty("user_id") UUID userId,
        String content,
        @JsonProperty("created_at") OffsetDateTime createdAt,
        @JsonProperty("profiles") PostgrestPostDto.Author author
) {
    public Comment toDomain() {
        return new Comment(
                id,
                postId,
                userId,
                author != null ? author.username() : null,
                author != null ? author.avatarUrl() : null,
                content,
                createdAt
        );
    }

    public record InsertPayload(
            @JsonProperty("post_id") UUID postId,
            @JsonProperty("user_id") UUID userId,
            String content
    ) {
    }
}
