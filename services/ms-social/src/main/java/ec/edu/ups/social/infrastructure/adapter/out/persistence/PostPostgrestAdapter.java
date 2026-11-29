package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.exception.UpstreamPersistenceException;
import ec.edu.ups.social.domain.model.Post;
import ec.edu.ups.social.domain.port.out.PostRepositoryPort;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestIdDto;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestPostDto;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Repository;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

/**
 * Capa: Infrastructure (Outbound Adapter - Posts PostgREST)
 * Responsabilidad: Consultas enriquecidas del feed (Embedded Resources para
 *   evitar N+1) y operaciones CRUD sobre `posts` respetando RLS.
 */
@Repository
public class PostPostgrestAdapter implements PostRepositoryPort {

    private static final Logger log = LoggerFactory.getLogger(PostPostgrestAdapter.class);
    private static final String PREFER_HEADER = "Prefer";
    private static final String RETURN_REPRESENTATION = "return=representation";
    private static final String POST_FEED_SELECT = "*,profiles!posts_user_id_fkey(username,avatar_url),likes(user_id),comments(count)";
    private static final String POST_WRITE_SELECT = "*,profiles!posts_user_id_fkey(username,avatar_url)";

    private final WebClient supabaseWebClient;
    private final ObjectMapper objectMapper;

    public PostPostgrestAdapter(WebClient supabaseWebClient, ObjectMapper objectMapper) {
        this.supabaseWebClient = supabaseWebClient;
        this.objectMapper = objectMapper;
    }

    @Override
    public Flux<Post> findFeed(UUID currentUserId, UUID filterUserId, int limit, int offset) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> {
                    var builder = uriBuilder
                            .path("/posts")
                            .queryParam("select", POST_FEED_SELECT)
                            .queryParam("order", "created_at.desc")
                            .queryParam("limit", limit)
                            .queryParam("offset", offset);
                    if (filterUserId != null) {
                        builder.queryParam("user_id", "eq." + filterUserId);
                    }
                    return builder.build();
                })
                .retrieve()
                .bodyToMono(String.class)
                .flatMapMany(raw -> Flux.fromIterable(parsePostList(raw, currentUserId)))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findFeed"));
    }

    @Override
    public Mono<Post> create(UUID userId, UUID processingRequestId, String imageUrl, String caption) {
        PostgrestPostDto.InsertPayload payload = new PostgrestPostDto.InsertPayload(
                userId,
                processingRequestId,
                imageUrl,
                caption
        );

        return supabaseWebClient.post()
                .uri(uriBuilder -> uriBuilder
                        .path("/posts")
                        .queryParam("select", POST_WRITE_SELECT)
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToMono(String.class)
                .map(raw -> parseSinglePost(raw, userId))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "createPost"));
    }

    private List<Post> parsePostList(String rawJson, UUID currentUserId) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            List<Post> posts = new ArrayList<>();
            if (root.isArray()) {
                for (JsonNode item : root) {
                    PostgrestPostDto dto = objectMapper.treeToValue(item, PostgrestPostDto.class);
                    if (dto != null && dto.id() != null) {
                        posts.add(dto.toDomain(currentUserId));
                    } else {
                        log.warn("PostgREST findFeed devolvió elemento sin id. Raw JSON: {}", rawJson);
                    }
                }
            }
            return posts;
        } catch (Exception ex) {
            log.error("Error parseando findFeed de PostgREST. Raw JSON: {}", rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando respuesta de PostgREST", ex);
        }
    }

    private Post parseSinglePost(String rawJson, UUID userId) {
        try {
            JsonNode root = objectMapper.readTree(rawJson);
            JsonNode node = root.isArray() && !root.isEmpty() ? root.get(0) : root;
            PostgrestPostDto dto = objectMapper.treeToValue(node, PostgrestPostDto.class);
            if (dto == null || dto.id() == null) {
                log.error("PostgREST devolvió un post sin id. Raw JSON: {}", rawJson);
                throw new UpstreamPersistenceException(
                        "Respuesta inesperada de PostgREST al crear post: " + rawJson);
            }
            return dto.toDomain(userId);
        } catch (UpstreamPersistenceException ex) {
            throw ex;
        } catch (Exception ex) {
            log.error("Error parseando respuesta de PostgREST al crear post. Raw JSON: {}", rawJson, ex);
            throw new UpstreamPersistenceException("Error parseando respuesta de PostgREST", ex);
        }
    }

    @Override
    public Mono<Post> updateCaption(UUID postId, UUID userId, String caption) {
        PostgrestPostDto.CaptionPatchPayload payload = new PostgrestPostDto.CaptionPatchPayload(
                caption,
                OffsetDateTime.now(ZoneOffset.UTC)
        );

        return supabaseWebClient.patch()
                .uri(uriBuilder -> uriBuilder
                        .path("/posts")
                        .queryParam("id", "eq." + postId)
                        .queryParam("user_id", "eq." + userId)
                        .queryParam("select", POST_WRITE_SELECT)
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToFlux(PostgrestPostDto.class)
                .next()
                .map(dto -> dto.toDomain(userId))
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "updatePostCaption"));
    }

    @Override
    public Mono<Boolean> deleteByIdAndUserId(UUID postId, UUID userId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/posts")
                        .queryParam("id", "eq." + postId)
                        .queryParam("user_id", "eq." + userId)
                        .queryParam("select", "id")
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deletePost"));
    }

    @Override
    public Mono<Boolean> existsById(UUID postId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/posts")
                        .queryParam("id", "eq." + postId)
                        .queryParam("select", "id")
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "postExistsById"));
    }
}
