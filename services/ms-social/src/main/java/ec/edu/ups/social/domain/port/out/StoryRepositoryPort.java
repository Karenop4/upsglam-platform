package ec.edu.ups.social.domain.port.out;

import ec.edu.ups.social.domain.model.Story;
import java.util.Set;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

public interface StoryRepositoryPort {

    Flux<Story> findActiveStoriesByUserIds(Set<UUID> authorIds, int limit);

    Mono<Story> create(UUID userId, UUID processingRequestId, String imageUrl, String caption);

    Mono<Boolean> deleteByIdAndUserId(UUID storyId, UUID userId);

    Mono<Boolean> existsById(UUID storyId);

    /** Autor de la historia si existe y no ha expirado; vacío en otro caso. */
    Mono<UUID> findActiveAuthorId(UUID storyId);

    /** Crea o reemplaza la reacción del usuario (una por historia). */
    Mono<Void> upsertReaction(UUID storyId, UUID userId, String emoji);

    /** Elimina la reacción del usuario; no falla si no existía. */
    Mono<Void> deleteReaction(UUID storyId, UUID userId);
}
