package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.port.in.FollowUseCasePort;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.ProfileResponseDto;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Inbound Web Adapter - Follows)
 * Rutas expuestas al borde como /api/v1/social/profile/{profileId}/follow(ers|ing).
 */
@RestController
@RequestMapping("/social/profile")
public class FollowController {

    private final FollowUseCasePort followUseCase;

    public FollowController(FollowUseCasePort followUseCase) {
        this.followUseCase = followUseCase;
    }

    @PostMapping("/{profileId}/follow")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> follow(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID profileId) {
        return followUseCase.follow(userId, profileId);
    }

    @DeleteMapping("/{profileId}/follow")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public Mono<Void> unfollow(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @PathVariable UUID profileId) {
        return followUseCase.unfollow(userId, profileId);
    }

    @GetMapping("/{profileId}/followers")
    public Flux<ProfileResponseDto> getFollowers(
            @PathVariable UUID profileId,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        return followUseCase.getFollowers(profileId, limit, offset)
                .map(ProfileResponseDto::fromDomain);
    }

    @GetMapping("/{profileId}/following")
    public Flux<ProfileResponseDto> getFollowing(
            @PathVariable UUID profileId,
            @RequestParam(defaultValue = "20") int limit,
            @RequestParam(defaultValue = "0") int offset) {
        return followUseCase.getFollowing(profileId, limit, offset)
                .map(ProfileResponseDto::fromDomain);
    }
}
