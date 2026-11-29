package ec.edu.ups.social.domain.port.in;

import ec.edu.ups.social.domain.model.Comment;
import ec.edu.ups.social.domain.model.Like;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Inbound Port - Interactions Use Case)
 */
public interface InteractionUseCasePort {

    Mono<Like> addLike(UUID postId, UUID userId);

    Mono<Void> removeLike(UUID postId, UUID userId);

    Flux<Comment> getComments(UUID postId, int limit, int offset);

    Mono<Comment> addComment(UUID postId, UUID userId, String content);

    Mono<Void> deleteComment(UUID commentId, UUID userId);
}
