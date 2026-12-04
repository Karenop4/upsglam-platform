package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.Story;
import java.time.OffsetDateTime;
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
        @JsonProperty("profiles") PostgrestPostDto.Author author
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
                expiresAt
        );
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
