package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.Post;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestPostDto(
        UUID id,
        @JsonProperty("user_id") UUID userId,
        @JsonProperty("processing_request_id") UUID processingRequestId,
        @JsonProperty("image_url") String imageUrl,
        String caption,
        @JsonProperty("created_at") OffsetDateTime createdAt,
        @JsonProperty("updated_at") OffsetDateTime updatedAt,
        @JsonProperty("profiles") Author author,
        @JsonProperty("likes") List<LikeRef> likes,
        @JsonProperty("comments") List<CountRef> comments
) {
    public Post toDomain(UUID currentUserId) {
        long likesCount = likes != null ? likes.size() : 0L;
        boolean likedByMe = currentUserId != null
                && likes != null
                && likes.stream().anyMatch(like -> currentUserId.equals(like.userId()));
        long commentsCount = (comments != null && !comments.isEmpty())
                ? comments.getFirst().count()
                : 0L;

        return new Post(
                id,
                userId,
                author != null ? author.username() : null,
                author != null ? author.avatarUrl() : null,
                processingRequestId,
                imageUrl,
                caption,
                likesCount,
                commentsCount,
                likedByMe,
                createdAt,
                updatedAt
        );
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Author(
            String username,
            @JsonProperty("avatar_url") String avatarUrl
    ) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record LikeRef(@JsonProperty("user_id") UUID userId) {
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record CountRef(long count) {
    }

    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record InsertPayload(
            @JsonProperty("user_id") UUID userId,
            @JsonProperty("processing_request_id") UUID processingRequestId,
            @JsonProperty("image_url") String imageUrl,
            String caption
    ) {
    }

    public record CaptionPatchPayload(
            String caption,
            @JsonProperty("updated_at") OffsetDateTime updatedAt
    ) {
    }
}
