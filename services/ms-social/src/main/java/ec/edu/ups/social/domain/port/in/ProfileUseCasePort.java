package ec.edu.ups.social.domain.port.in;

import ec.edu.ups.social.domain.model.UserProfile;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Inbound Port - Profile Use Case)
 */
public interface ProfileUseCasePort {

    Mono<UserProfile> getMyProfile(UUID userId);

    Mono<UserProfile> getProfileById(UUID viewerId, UUID profileId);

    Flux<UserProfile> searchByUsername(String query, int limit);

    Mono<UserProfile> updateMyProfile(UUID userId, String username, String bio, String avatarUrl);
}
