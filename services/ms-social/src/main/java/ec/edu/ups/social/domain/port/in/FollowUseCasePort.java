package ec.edu.ups.social.domain.port.in;

import ec.edu.ups.social.domain.model.UserProfile;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Domain (Inbound Port - Follow Use Case)
 */
public interface FollowUseCasePort {

    Mono<Void> follow(UUID followerId, UUID targetUserId);

    Mono<Void> unfollow(UUID followerId, UUID targetUserId);

    Flux<UserProfile> getFollowers(UUID profileId, int limit, int offset);

    Flux<UserProfile> getFollowing(UUID profileId, int limit, int offset);
}
