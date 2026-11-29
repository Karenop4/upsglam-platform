package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.Like;
import java.time.OffsetDateTime;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestLikeDto(
        @JsonProperty("post_id") UUID postId,
        @JsonProperty("user_id") UUID userId,
        @JsonProperty("created_at") OffsetDateTime createdAt
) {
    public Like toDomain() {
        return new Like(postId, userId, createdAt);
    }

    public record InsertPayload(
            @JsonProperty("post_id") UUID postId,
            @JsonProperty("user_id") UUID userId
    ) {
    }
}
