package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.port.in.InteractionUseCasePort;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.CommentRequestDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.CommentResponseDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.LikeResponseDto;
import jakarta.validation.Valid;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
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
 * Capa: Infrastructure (Inbound Web Adapter - Likes & Comments)
 * Rutas expuestas al borde como /api/v1/social/posts/{postId}/likes|comments y
 * /api/v1/social/comments/{commentId}.
 */
@RestController
@RequestMapping("/social")
public class InteractionController {

    private final InteractionUseCasePort interactionUseCase;

    public InteractionController(InteractionUseCasePort interactionUseCase) {
        this.interactionUseCase = interactionUseCase;
    }

    @PostMapping("/posts/{postId}/likes")
    @ResponseStatus(HttpStatus.CREATED)
    public Mono<LikeResponseDto> addLike(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID postId) {
        return interactionUseCase.addLike(postId, userId)
                .map(LikeResponseDto::fromDomain);
    }

    @DeleteMapping("/posts/{postId}/likes")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> removeLike(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID postId) {
        return interactionUseCase.removeLike(postId, userId);
    }

    @GetMapping("/posts/{postId}/comments")
    public Flux<CommentResponseDto> getComments(
            @PathVariable UUID postId,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        return interactionUseCase.getComments(postId, limit, offset)
                .map(CommentResponseDto::fromDomain);
    }

    @PostMapping("/posts/{postId}/comments")
    @ResponseStatus(HttpStatus.CREATED)
    public Mono<CommentResponseDto> addComment(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID postId,
            @Valid @RequestBody CommentRequestDto request) {
        return interactionUseCase.addComment(postId, userId, request.content())
                .map(CommentResponseDto::fromDomain);
    }

    @DeleteMapping("/comments/{commentId}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> deleteComment(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID commentId) {
        return interactionUseCase.deleteComment(commentId, userId);
    }
}
