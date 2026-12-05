package ec.edu.ups.social.application.usecase;

import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ForbiddenOperationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.model.Story;
import ec.edu.ups.social.domain.model.StoryReaction;
import ec.edu.ups.social.domain.port.in.StoryUseCasePort;
import ec.edu.ups.social.domain.port.out.FollowRepositoryPort;
import ec.edu.ups.social.domain.port.out.StoryRepositoryPort;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.UUID;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Application (Use Case - Stories 24h)
 */
@Service
public class StoryUseCaseImpl implements StoryUseCasePort {

    private static final int MAX_CAPTION_LENGTH = 300;
    private static final int MAX_URL_LENGTH = 2048;

    private final StoryRepositoryPort storyRepository;
    private final FollowRepositoryPort followRepository;

    public StoryUseCaseImpl(
            StoryRepositoryPort storyRepository,
            FollowRepositoryPort followRepository) {
        this.storyRepository = storyRepository;
        this.followRepository = followRepository;
    }

    @Override
    public Flux<Story> getActiveStories(UUID viewerId, int limit) {
        if (limit < 1 || limit > 100) {
            return Flux.error(new DomainValidationException("limit debe estar entre 1 y 100"));
        }
        return followRepository.findFollowingIds(viewerId)
                .onErrorReturn(Set.of())
                .flatMapMany(followingIds -> {
                    Set<UUID> authorIds = new LinkedHashSet<>();
                    authorIds.add(viewerId);
                    authorIds.addAll(followingIds);
                    return storyRepository.findActiveStoriesByUserIds(authorIds, limit);
                });
    }

    @Override
    public Mono<Story> createStory(UUID userId, UUID processingRequestId, String imageUrl, String caption) {
        if (imageUrl == null || imageUrl.isBlank()) {
            return Mono.error(new DomainValidationException("imageUrl es obligatorio"));
        }
        String normalizedUrl = imageUrl.trim();
        if (normalizedUrl.length() > MAX_URL_LENGTH
                || (!normalizedUrl.startsWith("http://") && !normalizedUrl.startsWith("https://"))) {
            return Mono.error(new DomainValidationException("imageUrl debe ser una URL http:// o https:// válida"));
        }
        String normalizedCaption = caption != null ? caption.trim() : null;
        if (normalizedCaption != null && normalizedCaption.length() > MAX_CAPTION_LENGTH) {
            return Mono.error(new DomainValidationException(
                    "El texto de la historia no puede superar los " + MAX_CAPTION_LENGTH + " caracteres"));
        }
        return storyRepository.create(userId, processingRequestId, normalizedUrl, normalizedCaption);
    }

    @Override
    public Mono<Void> deleteStory(UUID storyId, UUID userId) {
        return storyRepository.deleteByIdAndUserId(storyId, userId)
                .flatMap(deleted -> {
                    if (Boolean.TRUE.equals(deleted)) {
                        return Mono.empty();
                    }
                    return storyRepository.existsById(storyId)
                            .flatMap(exists -> exists
                                    ? Mono.error(new ForbiddenOperationException(
                                            "No tienes permiso para eliminar esta historia"))
                                    : Mono.error(new ResourceNotFoundException(
                                            "Historia no encontrada: " + storyId)));
                });
    }

    @Override
    public Mono<Void> reactToStory(UUID storyId, UUID userId, String emoji) {
        if (!StoryReaction.isAllowed(emoji)) {
            return Mono.error(new DomainValidationException(
                    "Reacción no permitida. Use una de: " + String.join(" ", StoryReaction.CATALOG)));
        }
        return storyRepository.findActiveAuthorId(storyId)
                .switchIfEmpty(Mono.error(new ResourceNotFoundException(
                        "Historia no encontrada o expirada: " + storyId)))
                .flatMap(authorId -> authorId.equals(userId)
                        ? Mono.error(new DomainValidationException("No puedes reaccionar a tu propia historia"))
                        : storyRepository.upsertReaction(storyId, userId, emoji));
    }

    @Override
    public Mono<Void> removeReaction(UUID storyId, UUID userId) {
        return storyRepository.deleteReaction(storyId, userId);
    }
}
