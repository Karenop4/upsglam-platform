package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.domain.port.in.ProfileUseCasePort;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.ProfileResponseDto;
import ec.edu.ups.social.infrastructure.adapter.in.web.dto.UpdateProfileRequestDto;
import jakarta.validation.Valid;
import java.util.UUID;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Inbound Web Adapter - Profile)
 * Rutas expuestas al borde como /api/v1/social/profile/me (el Gateway recorta /api/v1).
 */
@RestController
@RequestMapping("/social/profile")
public class ProfileController {

    private final ProfileUseCasePort profileUseCase;

    public ProfileController(ProfileUseCasePort profileUseCase) {
        this.profileUseCase = profileUseCase;
    }

    @GetMapping("/me")
    public Mono<ProfileResponseDto> getMyProfile(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId) {
        return profileUseCase.getMyProfile(userId)
                .map(ProfileResponseDto::fromDomain);
    }

    @GetMapping("/search")
    public Flux<ProfileResponseDto> searchProfiles(
            @RequestParam(name = "q", defaultValue = "") String query,
            @RequestParam(defaultValue = "20") int limit) {
        return profileUseCase.searchByUsername(query, limit)
                .map(ProfileResponseDto::fromDomain);
    }

    @GetMapping("/{profileId}")
    public Mono<ProfileResponseDto> getProfileById(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID viewerId,
            @PathVariable UUID profileId) {
        return profileUseCase.getProfileById(viewerId, profileId)
                .map(ProfileResponseDto::fromDomain);
    }

    @PatchMapping("/me")
    public Mono<ProfileResponseDto> updateMyProfile(
            @RequestHeader(AuthContextWebFilter.USER_ID_HEADER) UUID userId,
            @Valid @RequestBody UpdateProfileRequestDto request) {
        return profileUseCase.updateMyProfile(
                        userId,
                        request.username(),
                        request.bio(),
                        request.avatarUrl())
                .map(ProfileResponseDto::fromDomain);
    }
}
