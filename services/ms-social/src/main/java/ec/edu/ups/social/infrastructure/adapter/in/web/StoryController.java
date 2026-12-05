package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.port.in.StoryUseCasePort;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.StoryReactionRequestDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.StoryRequestDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.StoryResponseDto;
import jakarta.validation.Valid;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Inbound Web Adapter - Stories 24h)
 * Rutas expuestas al borde como /api/v1/social/stories/** (el Gateway recorta /api/v1).
 */
@RestController
@RequestMapping("/social/stories")
public class StoryController {

    private final StoryUseCasePort storyUseCase;

    public StoryController(StoryUseCasePort storyUseCase) {
        this.storyUseCase = storyUseCase;
    }

    @GetMapping
    public Flux<StoryResponseDto> getActiveStories(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @RequestParam(defaultValue = "50") int limit) {
        return storyUseCase.getActiveStories(userId, limit)
                .map(story -> StoryResponseDto.fromDomain(story, userId));
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public Mono<StoryResponseDto> createStory(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @Valid @RequestBody StoryRequestDto request) {
        return storyUseCase.createStory(
                        userId,
                        request.processingRequestId(),
                        request.imageUrl(),
                        request.caption())
                .map(story -> StoryResponseDto.fromDomain(story, userId));
    }

    @DeleteMapping("/{storyId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> deleteStory(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID storyId) {
        return storyUseCase.deleteStory(storyId, userId);
    }

    @PutMapping("/{storyId}/reaction")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> reactToStory(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID storyId,
            @Valid @RequestBody StoryReactionRequestDto request) {
        return storyUseCase.reactToStory(storyId, userId, request.emoji());
    }

    @DeleteMapping("/{storyId}/reaction")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> removeReaction(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID storyId) {
        return storyUseCase.removeReaction(storyId, userId);
    }
}
