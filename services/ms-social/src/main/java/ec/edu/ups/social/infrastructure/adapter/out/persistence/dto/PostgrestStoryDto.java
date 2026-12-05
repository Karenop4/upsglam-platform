package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.Story;
import ec.edu.ups.social.domain.model.StoryReaction;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestStoryDto(
        UUID id,
        @JsonProperty("user_id") UUID userId,
        @JsonProperty("processing_request_id") UUID processingRequestId,
        @JsonProperty("image_url") String imageUrl,
        String caption,
        @JsonProperty("created_at") OffsetDateTime createdAt,
        @JsonProperty("expires_at") OffsetDateTime expiresAt,
        @JsonProperty("profiles") PostgrestPostDto.Author author,
        @JsonProperty("story_reactions") List<Reaction> reactions
) {
    public Story toDomain() {
        return new Story(
                id,
                userId,
                author != null ? author.username() : null,
                author != null ? author.avatarUrl() : null,
                processingRequestId,
                imageUrl,
                caption,
                createdAt,
                expiresAt,
                reactions == null ? List.of() : reactions.stream().map(Reaction::toDomain).toList()
        );
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Reaction(
            String emoji,
            @JsonProperty("user_id") UUID userId,
            @JsonProperty("created_at") OffsetDateTime createdAt,
            @JsonProperty("profiles") PostgrestPostDto.Author author
    ) {
        StoryReaction toDomain() {
            return new StoryReaction(
                    userId,
                    author != null ? author.username() : null,
                    author != null ? author.avatarUrl() : null,
                    emoji,
                    createdAt
            );
        }
    }

    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record InsertPayload(
            @JsonProperty("user_id") UUID userId,
            @JsonProperty("processing_request_id") UUID processingRequestId,
            @JsonProperty("image_url") String imageUrl,
            String caption
    ) {
    }
}
