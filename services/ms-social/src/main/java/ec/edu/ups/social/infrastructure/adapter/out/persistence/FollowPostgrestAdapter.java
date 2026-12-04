package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.exception.UpstreamPersistenceException;
import ec.edu.ups.social.domain.model.UserProfile;
import ec.edu.ups.social.domain.port.out.FollowRepositoryPort;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestProfileDto;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Repository;
import org.springframework.web.reactive.function.client.WebClient;
import org.springframework.web.reactive.function.client.WebClientResponseException;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * Capa: Infrastructure (Outbound Adapter - Follow PostgREST)
 * Responsabilidad: Operaciones reactivas sobre `public.follows` respetando RLS
 *   y desambiguación explícita de claves foráneas en PostgREST.
 */
@Repository
public class FollowPostgrestAdapter implements FollowRepositoryPort {

    private static final Logger log = LoggerFactory.getLogger(FollowPostgrestAdapter.class);
    private static final String PREFER_HEADER = "Prefer";

    private final WebClient supabaseWebClient;
    private final ObjectMapper objectMapper;

    public FollowPostgrestAdapter(WebClient supabaseWebClient, ObjectMapper objectMapper) {
        this.supabaseWebClient = supabaseWebClient;
        this.objectMapper = objectMapper;
    }

    @Override
    public Mono<Void> createFollow(UUID followerId, UUID followingId) {
        Map<String, String> payload = Map.of(
                "follower_id", followerId.toString(),
                "following_id", followingId.toString()
        );
        return supabaseWebClient.post()
                .uri("/follows")
                .header(PREFER_HEADER, "resolution=ignore-duplicates,return=minimal")
                .bodyValue(payload)
                .retrieve()
                .toBodilessEntity()
                .then()
                .onErrorResume(WebClientResponseException.class, ex -> {
                    if (ex.getStatusCode().value() == HttpStatus.CONFLICT.value()) {
                        return Mono.empty();
                    }
                    return Mono.error(PostgrestErrorMapper.map(ex, "createFollow"));
                })
                .onErrorMap(ex -> !(ex instanceof RuntimeException && ex.getClass().getPackageName()
                                .startsWith("ec.edu.ups.social.domain.exception")),
                        ex -> PostgrestErrorMapper.map(ex, "createFollow"));
    }

    @Override
    public Mono<Void> deleteFollow(UUID followerId, UUID followingId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/follows")
                        .queryParam("follower_id", "eq." + followerId)
                        .queryParam("following_id", "eq." + followingId)
                        .build())
                .retrieve()
                .toBodilessEntity()
                .then()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deleteFollow"));
    }

    @Override
    public Mono<Boolean> isFollowing(UUID followerId, UUID followingId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/follows")
                        .queryParam("select", "following_id")
                        .queryParam("follower_id", "eq." + followerId)
                        .queryParam("following_id", "eq." + followingId)
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .map(raw -> !parseUuidField(raw, "following_id").isEmpty())
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "isFollowing"));
    }

    @Override
    public Mono<Set<UUID>> findFollowingIds(UUID followerId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/follows")
                        .queryParam("select", "following_id")
                        .queryParam("follower_id", "eq." + followerId)
                        .queryParam("limit", 500)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .map(raw -> parseUuidField(raw, "following_id"))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findFollowingIds"));
    }

    @Override
    public Flux<UserProfile> findFollowers(UUID profileId, int limit, int offset) {
        String select = "profile:profiles!follows_follower_id_fkey(*)";
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/follows")
                        .queryParam("select", select)
                        .queryParam("following_id", "eq." + profileId)
                        .queryParam("order", "created_at.desc")
                        .queryParam("limit", limit)
                        .queryParam("offset", offset)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .flatMapMany(raw -> Flux.fromIterable(parseEmbeddedProfiles(raw)))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findFollowers"));
    }

    @Override
    public Flux<UserProfile> findFollowing(UUID profileId, int limit, int offset) {
        String select = "profile:profiles!follows_following_id_fkey(*)";
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/follows")
                        .queryParam("select", select)
                        .queryParam("follower_id", "eq." + profileId)
                        .queryParam("order", "created_at.desc")
                        .queryParam("limit", limit)
                        .queryParam("offset", offset)
                        .build())
                .retrieve()
                .bodyToMono(String.class)
                .flatMapMany(raw -> Flux.fromIterable(parseEmbeddedProfiles(raw)))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findFollowing"));
    }

    private Set<UUID> parseUuidField(String rawJson, String field) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            Set<UUID> result = new LinkedHashSet<>();
            if (root.isArray()) {
                for (JsonNode item : root) {
                    JsonNode val = item.get(field);
                    if (val != null && val.isString() && !val.asString().isBlank()) {
                        result.add(UUID.fromString(val.asString()));
                    }
                }
            }
            return result;
        } catch (Exception ex) {
            log.error("Error parseando follows ({}) de PostgREST. Raw: {}", field, rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando follows de PostgREST", ex);
        }
    }

    private List<UserProfile> parseEmbeddedProfiles(String rawJson) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            List<UserProfile> profiles = new ArrayList<>();
            if (root.isArray()) {
                for (JsonNode item : root) {
                    JsonNode profileNode = item.get("profile");
                    if (profileNode != null && profileNode.isObject()) {
                        PostgrestProfileDto dto = objectMapper.treeToValue(profileNode, PostgrestProfileDto.class);
                        if (dto != null && dto.id() != null) {
                            profiles.add(dto.toDomain());
                        }
                    }
                }
            }
            return profiles;
        } catch (Exception ex) {
            log.error("Error parseando perfiles de follows. Raw: {}", rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando perfiles de follows", ex);
        }
    }
}
