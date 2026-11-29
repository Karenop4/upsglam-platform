package ec.edu.ups.social.infrastructure.adapter.out.persistence;

import ec.edu.ups.social.domain.model.UserProfile;
import ec.edu.ups.social.domain.port.out.ProfileRepositoryPort;
import ec.edu.ups.social.infrastructure.adapter.out.persistence.dto.PostgrestProfileDto;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.UUID;
import org.springframework.stereotype.Repository;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Outbound Adapter - Profile PostgREST)
 * Responsabilidad: Persistencia reactiva de perfiles contra Supabase PostgREST.
 *   El JWT se propaga automáticamente vía WebClientConfig (Reactor Context).
 */
@Repository
public class ProfilePostgrestAdapter implements ProfileRepositoryPort {

    private static final String PREFER_HEADER = "Prefer";
    private static final String RETURN_REPRESENTATION = "return=representation";

    private final WebClient supabaseWebClient;

    public ProfilePostgrestAdapter(WebClient supabaseWebClient) {
        this.supabaseWebClient = supabaseWebClient;
    }

    @Override
    public Mono<UserProfile> findById(UUID userId) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> uriBuilder
                        .path("/profiles")
                        .queryParam("id", "eq." + userId)
                        .queryParam("select", "*")
                        .queryParam("limit", 1)
                        .build())
                .retrieve()
                .bodyToFlux(PostgrestProfileDto.class)
                .next()
                .map(PostgrestProfileDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "findProfileById"));
    }

    @Override
    public Flux<UserProfile> searchByUsername(String query, int limit) {
        return supabaseWebClient.get()
                .uri(uriBuilder -> {
                    var builder = uriBuilder
                            .path("/profiles")
                            .queryParam("select", "*")
                            .queryParam("limit", limit);
                    if (query != null && !query.isBlank()) {
                        builder.queryParam("username", "ilike.*" + query + "*")
                                .queryParam("order", "username.asc");
                    } else {
                        builder.queryParam("order", "created_at.desc");
                    }
                    return builder.build();
                })
                .retrieve()
                .bodyToFlux(PostgrestProfileDto.class)
                .map(PostgrestProfileDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "searchProfiles"));
    }

    @Override
    public Mono<UserProfile> updatePartial(UUID userId, String username, String bio, String avatarUrl) {
        PostgrestProfileDto.PatchPayload payload = new PostgrestProfileDto.PatchPayload(
                username,
                bio,
                avatarUrl,
                OffsetDateTime.now(ZoneOffset.UTC)
        );

        return supabaseWebClient.patch()
                .uri(uriBuilder -> uriBuilder
                        .path("/profiles")
                        .queryParam("id", "eq." + userId)
                        .queryParam("select", "*")
                        .build())
                .header(PREFER_HEADER, RETURN_REPRESENTATION)
                .bodyValue(payload)
                .retrieve()
                .bodyToFlux(PostgrestProfileDto.class)
                .next()
                .map(PostgrestProfileDto::toDomain)
                .onErrorMap(ex -> PostgrestErrorMapper.map(ex, "updateProfile"));
    }
}
