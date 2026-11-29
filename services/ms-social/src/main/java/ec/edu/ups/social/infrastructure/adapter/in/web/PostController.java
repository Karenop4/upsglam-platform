package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.port.in.PostUseCasePort;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.PostRequestDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.PostResponseDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.UpdatePostCaptionRequestDto;
import jakarta.validation.Valid;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Inbound Web Adapter - Posts & Feed)
 * Rutas expuestas al borde como /api/v1/social/posts/** (el Gateway recorta /api/v1).
 */
@RestController
@RequestMapping("/social/posts")
public class PostController {

    private final PostUseCasePort postUseCase;

    public PostController(PostUseCasePort postUseCase) {
        this.postUseCase = postUseCase;
    }

    @GetMapping
    public Flux<PostResponseDto> getFeed(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @RequestParam(name = "userId", required = false) UUID filterUserId,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        return postUseCase.getFeed(userId, filterUserId, limit, offset)
                .map(PostResponseDto::fromDomain);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public Mono<PostResponseDto> createPost(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @Valid @RequestBody PostRequestDto request) {
        return postUseCase.createPost(
                        userId,
                        request.processingRequestId(),
                        request.imageUrl(),
                        request.caption())
                .map(PostResponseDto::fromDomain);
    }

    @PatchMapping("/{postId}")
    public Mono<PostResponseDto> updatePostCaption(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID postId,
            @Valid @RequestBody UpdatePostCaptionRequestDto request) {
        return postUseCase.updatePostCaption(postId, userId, request.caption())
                .map(PostResponseDto::fromDomain);
    }

    @DeleteMapping("/{postId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> deletePost(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID postId) {
        return postUseCase.deletePost(postId, userId);
    }
}
