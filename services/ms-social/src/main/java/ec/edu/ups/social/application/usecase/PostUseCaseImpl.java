package ec.edu.ups.social.application.usecase;

import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ForbiddenOperationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.model.Post;
import ec.edu.ups.social.domain.port.in.PostUseCasePort;
import ec.edu.ups.social.domain.port.out.PostRepositoryPort;
import java.util.UUID;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Application (Use Case - Posts & Feed)
 * Responsabilidad: Reglas de paginación, publicación, edición y borrado seguro
 *   de publicaciones propias.
 */
@Service
public class PostUseCaseImpl implements PostUseCasePort {

    private static final int MIN_LIMIT = 1;
    private static final int MAX_LIMIT = 50;
    private static final int MAX_CAPTION_LENGTH = 1000;
    private static final int MAX_URL_LENGTH = 2048;

    private final PostRepositoryPort postRepository;

    public PostUseCaseImpl(PostRepositoryPort postRepository) {
        this.postRepository = postRepository;
    }

    @Override
    public Flux<Post> getFeed(UUID currentUserId, UUID filterUserId, int limit, int offset) {
        if (limit < MIN_LIMIT || limit > MAX_LIMIT) {
            return Flux.error(new DomainValidationException(
                    "El parámetro limit debe estar entre " + MIN_LIMIT + " y " + MAX_LIMIT));
        }
        if (offset < 0) {
            return Flux.error(new DomainValidationException(
                    "El parámetro offset no puede ser negativo"));
        }
        return postRepository.findFeed(currentUserId, filterUserId, limit, offset);
    }

    @Override
    public Mono<Post> createPost(UUID userId, UUID processingRequestId, String imageUrl, String caption) {
        if (imageUrl == null || imageUrl.isBlank()) {
            return Mono.error(new DomainValidationException("imageUrl es obligatorio"));
        }
        String normalizedUrl = imageUrl.trim();
        if (normalizedUrl.length() > MAX_URL_LENGTH
                || (!normalizedUrl.startsWith("http://") && !normalizedUrl.startsWith("https://"))) {
            return Mono.error(new DomainValidationException(
                    "imageUrl debe ser una URL http:// o https:// válida"));
        }

        String normalizedCaption = caption != null ? caption.trim() : null;
        if (normalizedCaption != null && normalizedCaption.length() > MAX_CAPTION_LENGTH) {
            return Mono.error(new DomainValidationException(
                    "El caption no puede superar los " + MAX_CAPTION_LENGTH + " caracteres"));
        }

        return postRepository.create(userId, processingRequestId, normalizedUrl, normalizedCaption);
    }

    @Override
    public Mono<Post> updatePostCaption(UUID postId, UUID userId, String caption) {
        if (caption == null) {
            return Mono.error(new DomainValidationException("caption es obligatorio"));
        }
        String normalizedCaption = caption.trim();
        if (normalizedCaption.length() > MAX_CAPTION_LENGTH) {
            return Mono.error(new DomainValidationException(
                    "El caption no puede superar los " + MAX_CAPTION_LENGTH + " caracteres"));
        }

        return postRepository.updateCaption(postId, userId, normalizedCaption)
                .switchIfEmpty(Mono.defer(() -> postRepository.existsById(postId)
                        .flatMap(exists -> exists
                                ? Mono.error(new ForbiddenOperationException(
                                        "No tienes permiso para editar esta publicación"))
                                : Mono.error(new ResourceNotFoundException(
                                        "Publicación no encontrada: " + postId)))));
    }

    @Override
    public Mono<Void> deletePost(UUID postId, UUID userId) {
        return postRepository.deleteByIdAndUserId(postId, userId)
                .flatMap(deleted -> {
                    if (Boolean.TRUE.equals(deleted)) {
                        return Mono.empty();
                    }
                    return postRepository.existsById(postId)
                            .flatMap(exists -> exists
                                    ? Mono.error(new ForbiddenOperationException(
                                            "No tienes permiso para eliminar esta publicación"))
                                    : Mono.error(new ResourceNotFoundException(
                                            "Publicación no encontrada: " + postId)));
                });
    }
}
