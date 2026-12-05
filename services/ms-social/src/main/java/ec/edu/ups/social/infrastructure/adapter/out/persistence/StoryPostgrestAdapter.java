package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.exception.UpstreamPersistenceException;
import ec.edu.ups.social.domain.model.Story;
import ec.edu.ups.social.domain.port.out.StoryRepositoryPort;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestIdDto;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestStoryDto;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Repository;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * Capa: Infrastructure (Outbound Adapter - Stories PostgREST)
 */
@Repository
public class StoryPostgrestAdapter implements StoryRepositoryPort {

    private static final Logger log = LoggerFactory.getLogger(StoryPostgrestAdapter.class);
    private static final String PREFER_HEADER = "Prefer";
    private static final String RETURN_REPRESENTATION = "return=representation";
    private static final String STORY_SELECT = "*,profiles!stories_user_id_fkey(username,avatar_url),"
            + "story_reactions(emoji,user_id,created_at,profiles(username,avatar_url))";

    private final WebClient supabaseWebClient;
    private final ObjectMapper objectMapper;

    public StoryPostgrestAdapter(WebClient supabaseWebClient, ObjectMapper objectMapper) {
        this.supabaseWebClient = supabaseWebClient;
        this.objectMapper = objectMapper;
    }

    @Override
    public Flux<Story> findActiveStoriesByUserIds(Set<UUID> authorIds, int limit) {
        if (authorIds == null || authorIds.isEmpty()) {
            return Flux.empty();
        }
        String nowIso = OffsetDateTime.now(ZoneOffset.UTC).toString();
        String inFilter = authorIds.stream()
                .map(UUID::toString)
                .collect(Collectors.joining(",", "in.(", ")"));
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/stories")
                        .queryParam("select", STORY_SELECT)
                        .queryParam("user_id", inFilter)
                        .queryParam("expires_at", "gt." + nowIso)
                        .queryParam("order", "created_at.desc")
                        .queryParam("limit", limit)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .flatMapMany(raw -> Flux.fromIterable(parseStoryList(raw)))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findActiveStoriesByUserIds"));
    }

    @Override
    public Mono<Story> create(UUID userId, UUID processingRequestId, String imageUrl, String caption) {
        PostgrestStoryDto.InsertPayload payload = new PostgrestStoryDto.InsertPayload(
                userId,
                processingRequestId,
                imageUrl,
                caption
        );

        return supabaseWebClient.post()
                .uri(uriBuilder -> uriBuilder
                        .path("/stories")
                        .queryParam("select", STORY_SELECT)
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToMono(String.class)
                .map(this::parseSingleStory)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "createStory"));
    }

    @Override
    public Mono<Boolean> deleteByIdAndUserId(UUID storyId, UUID userId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/stories")
                        .queryParam("id", "eq." + storyId)
                        .queryParam("user_id", "eq." + userId)
                        .queryParam("select", "id")
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deleteStory"));
    }

    @Override
    public Mono<Boolean> existsById(UUID storyId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/stories")
                        .queryParam("id", "eq." + storyId)
                        .queryParam("select", "id")
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "storyExistsById"));
    }

    @Override
    public Mono<UUID> findActiveAuthorId(UUID storyId) {
        String nowIso = OffsetDateTime.now(ZoneOffset.UTC).toString();
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/stories")
                        .queryParam("id", "eq." + storyId)
                        .queryParam("expires_at", "gt." + nowIso)
                        .queryParam("select", "user_id")
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .flatMap(raw -> {
                    JsonNode root = objectMapper.readTree(raw);
                    return root.isArray() && !root.isEmpty() && root.get(0).hasNonNull("user_id")
                            ? Mono.just(UUID.fromString(root.get(0).get("user_id").asString()))
                            : Mono.<UUID>empty();
                })
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findActiveStoryAuthor"));
    }

    @Override
    public Mono<Void> upsertReaction(UUID storyId, UUID userId, String emoji) {
        return supabaseWebClient.post()
                .uri(uriBuilder -> uriBuilder
                        .path("/story_reactions")
                        .queryParam("on_conflict", "story_id,user_id")
                        .build())
                .header(PREFER_HEADER, "resolution=merge-duplicates,return=minimal")
                .bodyValue(Map.of("story_id", storyId, "user_id", userId, "emoji", emoji))
                .retrieve()
                .toBodilessEntity()
                .then()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "upsertStoryReaction"));
    }

    @Override
    public Mono<Void> deleteReaction(UUID storyId, UUID userId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/story_reactions")
                        .queryParam("story_id", "eq." + storyId)
                        .queryParam("user_id", "eq." + userId)
                        .build())
                .retrieve()
                .toBodilessEntity()
                .then()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deleteStoryReaction"));
    }

    private List<Story> parseStoryList(String rawJson) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            List<Story> stories = new ArrayList<>();
            if (root.isArray()) {
                for (JsonNode item : root) {
                    PostgrestStoryDto dto = objectMapper.treeToValue(item, PostgrestStoryDto.class);
                    if (dto != null && dto.id() != null) {
                        stories.add(dto.toDomain());
                    }
                }
            }
            return stories;
        } catch (Exception ex) {
            log.error("Error parseando stories de PostgREST. Raw JSON: {}", rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando historias de PostgREST", ex);
        }
    }

    private Story parseSingleStory(String rawJson) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            JsonNode node = root.isArray() && !root.isEmpty() ? root.get(0) : root;
            PostgrestStoryDto dto = objectMapper.treeToValue(node, PostgrestStoryDto.class);
            if (dto == null || dto.id() == null) {
                log.error("PostgREST devolvió una historia sin id. Raw JSON: {}", rawJson);
                throw new UpstreamPersistenceException("Respuesta inesperada al crear historia: " + rawJson);
            }
            return dto.toDomain();
        } catch (UpstreamPersistenceException ex) {
            throw ex;
        } catch (Exception ex) {
            log.error("Error parseando historia creada. Raw JSON: {}", rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando historia creada", ex);
        }
    }
}
