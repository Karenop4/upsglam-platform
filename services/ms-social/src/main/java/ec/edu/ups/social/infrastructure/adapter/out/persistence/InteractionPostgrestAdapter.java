package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.model.Comment;
import ec.edu.ups.social.domain.model.Like;
import ec.edu.ups.social.domain.port.out.InteractionRepositoryPort;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestCommentDto;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestIdDto;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestLikeDto;
import java.util.UUID;
import org.springframework.stereotype.Repository;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Outbound Adapter - Likes & Comments PostgREST)
 * Responsabilidad: Persistencia reactiva de reacciones y comentarios en
 *   Supabase PostgREST con metadatos de autor embebidos y respeto estricto a RLS.
 */
@Repository
public class InteractionPostgrestAdapter implements InteractionRepositoryPort {

    private static final String PREFER_HEADER = "Prefer";
    private static final String RETURN_REPRESENTATION = "return=representation";
    private static final String COMMENT_SELECT = "*,profiles!comments_user_id_fkey(username,avatar_url)";

    private final WebClient supabaseWebClient;

    public InteractionPostgrestAdapter(WebClient supabaseWebClient) {
        this.supabaseWebClient = supabaseWebClient;
    }

    @Override
    public Mono<Like> createLike(UUID postId, UUID userId) {
        PostgrestLikeDto.InsertPayload payload = new PostgrestLikeDto.InsertPayload(postId, userId);

        return supabaseWebClient.post()
                .uri("/likes")
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToFlux(PostgrestLikeDto.class)
                .next()
                .map(PostgrestLikeDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "createLike"));
    }

    @Override
    public Mono<Boolean> deleteLike(UUID postId, UUID userId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/likes")
                        .queryParam("post_id", "eq." + postId)
                        .queryParam("user_id", "eq." + userId)
                        .queryParam("select", "post_id")
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .retrieve()
                .bodyToFlux(PostgrestLikeDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deleteLike"));
    }

    @Override
    public Flux<Comment> findCommentsByPostId(UUID postId, int limit, int offset) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/comments")
                        .queryParam("post_id", "eq." + postId)
                        .queryParam("select", COMMENT_SELECT)
                        .queryParam("order", "created_at.asc")
                        .queryParam("limit", limit)
                        .queryParam("offset", offset)
                        .build())
                .retrieve()
                .bodyToFlux(PostgrestCommentDto.class)
                .map(PostgrestCommentDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findCommentsByPostId"));
    }

    @Override
    public Mono<Comment> createComment(UUID postId, UUID userId, String content) {
        PostgrestCommentDto.InsertPayload payload = new PostgrestCommentDto.InsertPayload(
                postId,
                userId,
                content
        );

        return supabaseWebClient.post()
                .uri(uriBuilder -> uriBuilder
                        .path("/comments")
                        .queryParam("select", COMMENT_SELECT)
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToFlux(PostgrestCommentDto.class)
                .next()
                .map(PostgrestCommentDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "createComment"));
    }

    @Override
    public Mono<Boolean> deleteCommentByIdAndUserId(UUID commentId, UUID userId) {
        return supabaseWebClient.delete()
                .uri(uriBuilder -> uriBuilder
                        .path("/comments")
                        .queryParam("id", "eq." + commentId)
                        .queryParam("user_id", "eq." + userId)
                        .queryParam("select", "id")
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "deleteComment"));
    }

    @Override
    public Mono<Boolean> commentExistsById(UUID commentId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/comments")
                        .queryParam("id", "eq." + commentId)
                        .queryParam("select", "id")
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToFlux(PostgrestIdDto.class)
                .hasElements()
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "commentExistsById"));
    }
}
