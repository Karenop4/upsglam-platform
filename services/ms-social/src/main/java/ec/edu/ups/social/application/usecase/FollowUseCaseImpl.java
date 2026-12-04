package ec.edu.ups.social.application.usecase;

import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.model.UserProfile;
import ec.edu.ups.social.domain.port.in.FollowUseCasePort;
import ec.edu.ups.social.domain.port.out.FollowRepositoryPort;
import ec.edu.ups.social.domain.port.out.ProfileRepositoryPort;
import java.util.UUID;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Application (Use Case - Follow)
 * Responsabilidad: Reglas de negocio para seguir/dejar de seguir y listar
 *   seguidores/seguidos de forma paginada.
 */
@Service
public class FollowUseCaseImpl implements FollowUseCasePort {

    private final FollowRepositoryPort followRepository;
    private final ProfileRepositoryPort profileRepository;

    public FollowUseCaseImpl(
            FollowRepositoryPort followRepository,
            ProfileRepositoryPort profileRepository) {
        this.followRepository = followRepository;
        this.profileRepository = profileRepository;
    }

    @Override
    public Mono<Void> follow(UUID followerId, UUID targetUserId) {
        if (followerId.equals(targetUserId)) {
            return Mono.error(new DomainValidationException("No puedes seguirte a ti mismo"));
        }
        return profileRepository.findById(targetUserId)
                .switchIfEmpty(Mono.error(new ResourceNotFoundException(
                        "Perfil no encontrado para el usuario " + targetUserId)))
                .then(followRepository.createFollow(followerId, targetUserId));
    }

    @Override
    public Mono<Void> unfollow(UUID followerId, UUID targetUserId) {
        if (followerId.equals(targetUserId)) {
            return Mono.empty();
        }
        return followRepository.deleteFollow(followerId, targetUserId);
    }

    @Override
    public Flux<UserProfile> getFollowers(UUID profileId, int limit, int offset) {
        if (limit < 1 || limit > 50 || offset < 0) {
            return Flux.error(new DomainValidationException(
                    "Parámetros de paginación inválidos (limit 1-50, offset >= 0)"));
        }
        return followRepository.findFollowers(profileId, limit, offset);
    }

    @Override
    public Flux<UserProfile> getFollowing(UUID profileId, int limit, int offset) {
        if (limit < 1 || limit > 50 || offset < 0) {
            return Flux.error(new DomainValidationException(
                    "Parámetros de paginación inválidos (limit 1-50, offset >= 0)"));
        }
        return followRepository.findFollowing(profileId, limit, offset);
    }
}
