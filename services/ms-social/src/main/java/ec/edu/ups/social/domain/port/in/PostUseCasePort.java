package ec.edu.ups.social.domain.port.in;

import ec.edu.ups.social.domain.model.Post;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Inbound Port - Post Use Case)
 */
public interface PostUseCasePort {

    Flux<Post> getFeed(UUID currentUserId, UUID filterUserId, int limit, int offset);

    Mono<Post> createPost(UUID userId, UUID processingRequestId, String imageUrl, String caption);

    Mono<Post> updatePostCaption(UUID postId, UUID userId, String caption);

    Mono<Void> deletePost(UUID postId, UUID userId);
}
