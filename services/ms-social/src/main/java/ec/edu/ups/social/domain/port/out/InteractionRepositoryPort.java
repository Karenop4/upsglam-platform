package ec.edu.ups.social.domain.port.out;

import ec.edu.ups.social.domain.model.Comment;
import ec.edu.ups.social.domain.model.Like;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Outbound Port - Interactions Persistence)
 */
public interface InteractionRepositoryPort {

    Mono<Like> createLike(UUID postId, UUID userId);

    Mono<Boolean> deleteLike(UUID postId, UUID userId);

    Flux<Comment> findCommentsByPostId(UUID postId, int limit, int offset);

    Mono<Comment> createComment(UUID postId, UUID userId, String content);

    Mono<Boolean> deleteCommentByIdAndUserId(UUID commentId, UUID userId);

    Mono<Boolean> commentExistsById(UUID commentId);
}
