package ec.edu.ups.social.domain.port.out;

import ec.edu.ups.social.domain.model.UserProfile;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Outbound Port - Profile Persistence)
 */
public interface ProfileRepositoryPort {

    Mono<UserProfile> findById(UUID userId);

    Flux<UserProfile> searchByUsername(String query, int limit);

    Mono<UserProfile> updatePartial(UUID userId, String username, String bio, String avatarUrl);
}
