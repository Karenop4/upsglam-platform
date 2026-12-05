package ec.edu.ups.social.domain.port.in;

import ec.edu.ups.social.domain.model.Story;
import java.util.UUID;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

public interface StoryUseCasePort {

    Flux<Story> getActiveStories(UUID viewerId, int limit);

    Mono<Story> createStory(UUID userId, UUID processingRequestId, String imageUrl, String caption);

    Mono<Void> deleteStory(UUID storyId, UUID userId);

    Mono<Void> reactToStory(UUID storyId, UUID userId, String emoji);

    Mono<Void> removeReaction(UUID storyId, UUID userId);
}
