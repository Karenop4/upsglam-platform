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
}
