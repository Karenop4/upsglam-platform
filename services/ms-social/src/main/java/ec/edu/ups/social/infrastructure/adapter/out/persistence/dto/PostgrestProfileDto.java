package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;
import ec.edu.ups.social.domain.model.UserProfile;
import java.time.OffsetDateTime;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestProfileDto(
        UUID id,
        String username,
        String bio,
        @JsonProperty("avatar_url") String avatarUrl,
        @JsonProperty("followers_count") Integer followersCount,
        @JsonProperty("following_count") Integer followingCount,
        @JsonProperty("created_at") OffsetDateTime createdAt,
        @JsonProperty("updated_at") OffsetDateTime updatedAt
) {
    public UserProfile toDomain() {
        return new UserProfile(
                id,
                username,
                bio,
                avatarUrl,
                followersCount != null ? followersCount : 0,
                followingCount != null ? followingCount : 0,
                false,
                createdAt,
                updatedAt
        );
    }

    @JsonInclude(JsonInclude.Include.NON_NULL)
    public record PatchPayload(
            String username,
            String bio,
            @JsonProperty("avatar_url") String avatarUrl,
            @JsonProperty("updated_at") OffsetDateTime updatedAt
    ) {
    }
}
