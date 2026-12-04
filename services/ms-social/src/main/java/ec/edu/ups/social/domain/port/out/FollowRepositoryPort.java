package ec.edu.ups.social.domain.port.out;

import ec.edu.ups.social.domain.model.UserProfile;
import java.util.Set;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Outbound Port - Follow Repository)
 */
public interface FollowRepositoryPort {

    Mono<Void> createFollow(UUID followerId, UUID followingId);

    Mono<Void> deleteFollow(UUID followerId, UUID followingId);

    Mono<Boolean> isFollowing(UUID followerId, UUID followingId);

    Mono<Set<UUID>> findFollowingIds(UUID followerId);

    Flux<UserProfile> findFollowers(UUID profileId, int limit, int offset);

    Flux<UserProfile> findFollowing(UUID profileId, int limit, int offset);
}
