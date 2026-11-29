package ec.edu.ups.social.domain.port.out;

import ec.edu.ups.social.domain.model.Post;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Outbound Port - Post Persistence)
 */
public interface PostRepositoryPort {

    Flux<Post> findFeed(UUID currentUserId, UUID filterUserId, int limit, int offset);

    Mono<Post> create(UUID userId, UUID processingRequestId, String imageUrl, String caption);

    Mono<Post> updateCaption(UUID postId, UUID userId, String caption);

    Mono<Boolean> deleteByIdAndUserId(UUID postId, UUID userId);

    Mono<Boolean> existsById(UUID postId);
}
