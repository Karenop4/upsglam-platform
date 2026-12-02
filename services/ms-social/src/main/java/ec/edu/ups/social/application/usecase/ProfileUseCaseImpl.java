package ec.edu.ups.social.application.usecase;

import ec.edu.ups.social.domain.exception.DomainValidationException;
import ec.edu.ups.social.domain.exception.ResourceNotFoundException;
import ec.edu.ups.social.domain.model.UserProfile;
import ec.edu.ups.social.domain.port.in.ProfileUseCasePort;
import ec.edu.ups.social.domain.port.out.FollowRepositoryPort;
import ec.edu.ups.social.domain.port.out.ProfileRepositoryPort;
import java.util.UUID;
import java.util.regex.Pattern;
import org.springframework.stereotype.Service;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Application (Use Case - Profile)
 * Responsabilidad: Reglas de negocio para consulta y edición del perfil propio.
 */
@Service
public class ProfileUseCaseImpl implements ProfileUseCasePort {

    private static final Pattern USERNAME_PATTERN = Pattern.compile("^[a-zA-Z0-9_]{3,50}$");
    private static final int MAX_BIO_LENGTH = 300;
    private static final int MAX_URL_LENGTH = 2048;

    private final ProfileRepositoryPort profileRepository;
    private final FollowRepositoryPort followRepository;

    public ProfileUseCaseImpl(
            ProfileRepositoryPort profileRepository,
            FollowRepositoryPort followRepository) {
        this.profileRepository = profileRepository;
        this.followRepository = followRepository;
    }

    @Override
    public Mono<UserProfile> getMyProfile(UUID userId) {
        return getProfileById(userId, userId);
    }

    @Override
    public Mono<UserProfile> getProfileById(UUID viewerId, UUID profileId) {
        Mono<UserProfile> profileMono = profileRepository.findById(profileId)
                .switchIfEmpty(Mono.error(new ResourceNotFoundException(
                        "Perfil no encontrado para el usuario " + profileId)));
        if (viewerId == null || viewerId.equals(profileId)) {
            return profileMono;
        }
        return profileMono.flatMap(profile ->
                followRepository.isFollowing(viewerId, profileId)
                        .onErrorReturn(false)
                        .map(profile::withFollowedByMe));
    }

    @Override
    public Flux<UserProfile> searchByUsername(String query, int limit) {
        if (limit < 1 || limit > 50) {
            return Flux.error(new DomainValidationException(
                    "El parámetro limit debe estar entre 1 y 50"));
        }
        String sanitized = query == null ? "" : query.trim().replaceAll("[^a-zA-Z0-9_]", "");
        return profileRepository.searchByUsername(sanitized, limit);
    }

    @Override
    public Mono<UserProfile> updateMyProfile(UUID userId, String username, String bio, String avatarUrl) {
        String normalizedUsername = username != null ? username.trim() : null;
        String normalizedBio = bio != null ? bio.trim() : null;
        String normalizedAvatar = avatarUrl != null ? avatarUrl.trim() : null;

        if (normalizedUsername == null && normalizedBio == null && normalizedAvatar == null) {
            return Mono.error(new DomainValidationException(
                    "Debes enviar al menos un campo para actualizar (username, bio o avatarUrl)"));
        }

        if (normalizedUsername != null && !USERNAME_PATTERN.matcher(normalizedUsername).matches()) {
            return Mono.error(new DomainValidationException(
                    "El username debe tener entre 3 y 50 caracteres (solo letras, números o guion bajo)"));
        }

        if (normalizedBio != null && normalizedBio.length() > MAX_BIO_LENGTH) {
            return Mono.error(new DomainValidationException(
                    "La biografía no puede superar los " + MAX_BIO_LENGTH + " caracteres"));
        }

        if (normalizedAvatar != null && !normalizedAvatar.isEmpty()) {
            if (normalizedAvatar.length() > MAX_URL_LENGTH
                    || (!normalizedAvatar.startsWith("http://") && !normalizedAvatar.startsWith("https://"))) {
                return Mono.error(new DomainValidationException(
                        "avatarUrl debe ser una URL http:// o https:// válida"));
            }
        }

        return profileRepository.updatePartial(userId, normalizedUsername, normalizedBio, normalizedAvatar)
                .switchIfEmpty(Mono.error(new ResourceNotFoundException(
                        "Perfil no encontrado para el usuario " + userId)));
    }
}
