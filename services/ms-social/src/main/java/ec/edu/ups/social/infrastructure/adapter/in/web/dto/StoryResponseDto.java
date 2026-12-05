package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import ec.edu.ups.social.domain.model.Story;
import ec.edu.ups.social.domain.model.StoryReaction;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

/**
 * Historia para la app. {@code myReaction} es la reacción del usuario que
 * consulta (o null). {@code reactions} contiene lo que RLS le deja ver: todas
 * las reacciones si es el autor de la historia; solo la propia en otro caso.
 */
public record StoryResponseDto(
        UUID id,
        UUID userId,
        String authorUsername,
        String authorAvatarUrl,
        UUID processingRequestId,
        String imageUrl,
        String caption,
        OffsetDateTime createdAt,
        OffsetDateTime expiresAt,
        String myReaction,
        List<Reaction> reactions
) {
    public record Reaction(
            UUID userId,
            String username,
            String avatarUrl,
            String emoji,
            OffsetDateTime createdAt
    ) {
        static Reaction fromDomain(StoryReaction r) {
            return new Reaction(r.userId(), r.username(), r.avatarUrl(), r.emoji(), r.createdAt());
        }
    }

    public static StoryResponseDto fromDomain(Story story, UUID viewerId) {
        String myReaction = story.reactions().stream()
                .filter(r -> r.userId() != null && r.userId().equals(viewerId))
                .map(StoryReaction::emoji)
                .findFirst()
                .orElse(null);
        return new StoryResponseDto(
                story.id(),
                story.userId(),
                story.authorUsername(),
                story.authorAvatarUrl(),
                story.processingRequestId(),
                story.imageUrl(),
                story.caption(),
                story.createdAt(),
                story.expiresAt(),
                myReaction,
                story.reactions().stream().map(Reaction::fromDomain).toList()
        );
    }
}
