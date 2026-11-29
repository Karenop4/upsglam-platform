package ec.edu.ups.social.application.usecase;

import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ForbiddenOperationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.model.Comment;
import ec.edu.ups.social.domain.model.Like;
import ec.edu.ups.social.domain.port.in.InteractionUseCasePort;
import ec.edu.ups.social.domain.port.out.InteractionRepositoryPort;
import java.util.UUID;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Application (Use Case - Likes & Comments)
 * Responsabilidad: Reglas de validación y propiedad para interacciones sociales.
 */
@Service
public class InteractionUseCaseImpl implements InteractionUseCasePort {

    private static final int MIN_LIMIT = 1;
    private static final int MAX_LIMIT = 100;
    private static final int MAX_COMMENT_LENGTH = 500;

    private final InteractionRepositoryPort interactionRepository;

    public InteractionUseCaseImpl(InteractionRepositoryPort interactionRepository) {
        this.interactionRepository = interactionRepository;
    }

    @Override
    public Mono<Like> addLike(UUID postId, UUID userId) {
        return interactionRepository.createLike(postId, userId);
    }

    @Override
    public Mono<Void> removeLike(UUID postId, UUID userId) {
        return interactionRepository.deleteLike(postId, userId)
                .flatMap(deleted -> Boolean.TRUE.equals(deleted)
                        ? Mono.empty()
                        : Mono.error(new ResourceNotFoundException(
                                "Like no encontrado para la publicación " + postId)));
    }

    @Override
    public Flux<Comment> getComments(UUID postId, int limit, int offset) {
        if (limit < MIN_LIMIT || limit > MAX_LIMIT) {
            return Flux.error(new DomainValidationException(
                    "El parámetro limit debe estar entre " + MIN_LIMIT + " y " + MAX_LIMIT));
        }
        if (offset < 0) {
            return Flux.error(new DomainValidationException(
                    "El parámetro offset no puede ser negativo"));
        }
        return interactionRepository.findCommentsByPostId(postId, limit, offset);
    }

    @Override
    public Mono<Comment> addComment(UUID postId, UUID userId, String content) {
        if (content == null || content.isBlank()) {
            return Mono.error(new DomainValidationException("El comentario no puede estar vacío"));
        }
        String normalized = content.trim();
        if (normalized.length() > MAX_COMMENT_LENGTH) {
            return Mono.error(new DomainValidationException(
                    "El comentario no puede superar los " + MAX_COMMENT_LENGTH + " caracteres"));
        }
        return interactionRepository.createComment(postId, userId, normalized);
    }

    @Override
    public Mono<Void> deleteComment(UUID commentId, UUID userId) {
        return interactionRepository.deleteCommentByIdAndUserId(commentId, userId)
                .flatMap(deleted -> {
                    if (Boolean.TRUE.equals(deleted)) {
                        return Mono.empty();
                    }
                    return interactionRepository.commentExistsById(commentId)
                            .flatMap(exists -> exists
                                    ? Mono.error(new ForbiddenOperationException(
                                            "No tienes permiso para eliminar este comentario"))
                                    : Mono.error(new ResourceNotFoundException(
                                            "Comentario no encontrado: " + commentId)));
                });
    }
}
