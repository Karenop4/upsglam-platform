package ec.edu.ups.social;

import static org.assertj.core.api.Assertions.assertThat;

import ec.edu.ups.social.infrastructure.config.WebClientConfig;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webtestclient.autoconfigure.AutoConfigureWebTestClient;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.reactive.server.WebTestClient;
import org.springframework.web.reactive.function.client.ClientRequest;
import org.springframework.web.reactive.function.client.ClientResponse;
import org.springframework.web.reactive.function.client.ExchangeFunction;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@AutoConfigureWebTestClient
@TestPropertySource(properties = {
        "upsglam.supabase.rest-url=http://mock-postgrest.local/rest/v1",
        "upsglam.supabase.anon-key=test-anon-key",
        "upsglam.supabase.connect-timeout-ms=2000",
        "upsglam.supabase.response-timeout=5s"
})
class MsSocialApplicationTests {

    private static final UUID USER_ID = UUID.fromString("11111111-1111-1111-1111-111111111111");
    private static final UUID OTHER_USER_ID = UUID.fromString("55555555-5555-5555-5555-555555555555");
    private static final UUID STORY_ID = UUID.fromString("66666666-6666-6666-6666-666666666666");
    private static final UUID OWN_STORY_ID = UUID.fromString("77777777-7777-7777-7777-777777777777");
    private static final UUID MISSING_STORY_ID = UUID.fromString("88888888-8888-8888-8888-888888888888");
    private static final UUID POST_ID = UUID.fromString("22222222-2222-2222-2222-222222222222");
    private static final UUID OTHER_POST_ID = UUID.fromString("33333333-3333-3333-3333-333333333333");
    private static final UUID COMMENT_ID = UUID.fromString("44444444-4444-4444-4444-444444444444");
    private static final String BEARER = "Bearer test-supabase-jwt";

    @Autowired
    private WebTestClient webTestClient;

    @Autowired
    private StubPostgrestRouter stubRouter;

    @TestConfiguration
    static class StubPostgrestConfig {

        @Bean
        StubPostgrestRouter stubPostgrestRouter() {
            return new StubPostgrestRouter();
        }

        @Bean
        @Primary
        WebClient testSupabaseWebClient(StubPostgrestRouter router) {
            return WebClient.builder()
                    .baseUrl("http://mock-postgrest.local/rest/v1")
                    .defaultHeader("apikey", "test-anon-key")
                    .defaultHeader(HttpHeaders.ACCEPT, MediaType.APPLICATION_JSON_VALUE)
                    .defaultHeader(HttpHeaders.CONTENT_TYPE, MediaType.APPLICATION_JSON_VALUE)
                    .filter(WebClientConfig.propagateAuthorizationHeader())
                    .exchangeFunction(router)
                    .build();
        }
    }

    static class StubPostgrestRouter implements ExchangeFunction {

        final AtomicReference<ClientRequest> lastRequest = new AtomicReference<>();

        @Override
        public Mono<ClientResponse> exchange(ClientRequest request) {
            lastRequest.set(request);
            String path = request.url().getPath();
            String query = request.url().getQuery() != null ? request.url().getQuery() : "";
            HttpMethod method = request.method();

            if (path.endsWith("/profiles") && method == HttpMethod.GET) {
                UUID targetId = query.contains(OTHER_USER_ID.toString()) ? OTHER_USER_ID : USER_ID;
                return jsonResponse(HttpStatus.OK, """
                        [{
                          "id": "%s",
                          "username": "camila_foto",
                          "bio": "Amante de la fotografía nocturna",
                          "avatar_url": "https://cdn.example.com/avatar.jpg",
                          "followers_count": 3,
                          "following_count": 2,
                          "created_at": "2026-11-29T10:00:00Z",
                          "updated_at": "2026-11-29T10:00:00Z"
                        }]
                        """.formatted(targetId));
            }

            if (path.endsWith("/follows") && method == HttpMethod.POST) {
                return Mono.just(ClientResponse.create(HttpStatus.CREATED).build());
            }

            if (path.endsWith("/follows") && method == HttpMethod.DELETE) {
                return Mono.just(ClientResponse.create(HttpStatus.NO_CONTENT).build());
            }

            if (path.endsWith("/follows") && method == HttpMethod.GET) {
                return jsonResponse(HttpStatus.OK, """
                        [{"following_id": "%s"}]
                        """.formatted(OTHER_USER_ID));
            }

            if (path.endsWith("/story_reactions") && method == HttpMethod.POST) {
                return Mono.just(ClientResponse.create(HttpStatus.CREATED).build());
            }

            if (path.endsWith("/story_reactions") && method == HttpMethod.DELETE) {
                return Mono.just(ClientResponse.create(HttpStatus.NO_CONTENT).build());
            }

            if (path.endsWith("/stories") && method == HttpMethod.GET && query.contains("select=user_id")) {
                if (query.contains("id=eq." + OWN_STORY_ID)) {
                    return jsonResponse(HttpStatus.OK, "[{\"user_id\": \"%s\"}]".formatted(USER_ID));
                }
                if (query.contains("id=eq." + STORY_ID)) {
                    return jsonResponse(HttpStatus.OK, "[{\"user_id\": \"%s\"}]".formatted(OTHER_USER_ID));
                }
                return jsonResponse(HttpStatus.OK, "[]");
            }

            if (path.endsWith("/stories") && method == HttpMethod.GET) {
                return jsonResponse(HttpStatus.OK, """
                        [{
                          "id": "%s",
                          "user_id": "%s",
                          "processing_request_id": null,
                          "image_url": "https://cdn.example.com/story.jpg",
                          "caption": "Historia de seguido",
                          "created_at": "2026-11-29T12:00:00Z",
                          "expires_at": "2026-11-30T12:00:00Z",
                          "profiles": {"username": "mateo", "avatar_url": null},
                          "story_reactions": [{
                            "emoji": "🔥",
                            "user_id": "%s",
                            "created_at": "2026-11-29T12:30:00Z",
                            "profiles": {"username": "camila_foto", "avatar_url": null}
                          }]
                        }]
                        """.formatted(STORY_ID, OTHER_USER_ID, USER_ID));
            }

            if (path.endsWith("/posts") && method == HttpMethod.GET && query.contains("id=eq." + OTHER_POST_ID)) {
                return jsonResponse(HttpStatus.OK, """
                        [{"id": "%s"}]
                        """.formatted(OTHER_POST_ID));
            }

            if (path.endsWith("/posts") && method == HttpMethod.GET) {
                return jsonResponse(HttpStatus.OK, """
                        [{
                          "id": "%s",
                          "user_id": "%s",
                          "processing_request_id": null,
                          "image_url": "https://cdn.example.com/photo.jpg",
                          "caption": "Atardecer en Cuenca",
                          "created_at": "2026-11-29T12:00:00Z",
                          "updated_at": "2026-11-29T12:00:00Z",
                          "profiles": {"username": "camila_foto", "avatar_url": "https://cdn.example.com/avatar.jpg"},
                          "likes": [{"user_id": "%s"}],
                          "comments": [{"count": 4}]
                        }]
                        """.formatted(POST_ID, USER_ID, USER_ID));
            }

            if (path.endsWith("/posts") && method == HttpMethod.PATCH && query.contains("id=eq." + OTHER_POST_ID)) {
                return jsonResponse(HttpStatus.OK, "[]");
            }

            if (path.endsWith("/likes") && method == HttpMethod.POST) {
                return jsonResponse(HttpStatus.CONFLICT, """
                        {"code":"23505","message":"duplicate key value violates unique constraint"}
                        """);
            }

            if (path.endsWith("/comments") && method == HttpMethod.POST) {
                return jsonResponse(HttpStatus.CREATED, """
                        [{
                          "id": "%s",
                          "post_id": "%s",
                          "user_id": "%s",
                          "content": "Increíble foto",
                          "created_at": "2026-11-29T12:05:00Z",
                          "profiles": {"username": "camila_foto", "avatar_url": null}
                        }]
                        """.formatted(COMMENT_ID, POST_ID, USER_ID));
            }

            if (path.endsWith("/comments") && method == HttpMethod.DELETE) {
                return jsonResponse(HttpStatus.OK, """
                        [{"id": "%s"}]
                        """.formatted(COMMENT_ID));
            }

            return jsonResponse(HttpStatus.NOT_FOUND, "[]");
        }

        private static Mono<ClientResponse> jsonResponse(HttpStatus status, String body) {
            return Mono.just(ClientResponse.create(status)
                    .header(HttpHeaders.CONTENT_TYPE, MediaType.APPLICATION_JSON_VALUE)
                    .body(body)
                    .build());
        }
    }

    @Test
    void actuatorHealthIsPublic() {
        webTestClient.get()
                .uri("/actuator/health")
                .exchange()
                .expectStatus().isOk();
    }

    @Test
    void socialEndpointsRejectMissingGatewayHeaders() {
        webTestClient.get()
                .uri("/social/profile/me")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.status").isEqualTo(401)
                .jsonPath("$.path").isEqualTo("/social/profile/me");
    }

    @Test
    void getMyProfilePropagatesAuthorizationHeaderToPostgrest() {
        webTestClient.get()
                .uri("/social/profile/me")
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isOk()
                .expectBody()
                .jsonPath("$.id").isEqualTo(USER_ID.toString())
                .jsonPath("$.username").isEqualTo("camila_foto");

        ClientRequest captured = stubRouter.lastRequest.get();
        assertThat(captured).isNotNull();
        assertThat(captured.headers().getFirst(HttpHeaders.AUTHORIZATION)).isEqualTo(BEARER);
        assertThat(captured.headers().getFirst("apikey")).isEqualTo("test-anon-key");
    }

    @Test
    void getFeedMapsEmbeddedAuthorAndInteractionCounters() {
        webTestClient.get()
                .uri("/social/posts?limit=10&offset=0")
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isOk()
                .expectBody()
                .jsonPath("$[0].id").isEqualTo(POST_ID.toString())
                .jsonPath("$[0].authorUsername").isEqualTo("camila_foto")
                .jsonPath("$[0].likesCount").isEqualTo(1)
                .jsonPath("$[0].commentsCount").isEqualTo(4)
                .jsonPath("$[0].likedByMe").isEqualTo(true);
    }

    @Test
    void patchForeignPostReturns403Forbidden() {
        webTestClient.patch()
                .uri("/social/posts/{postId}", OTHER_POST_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .contentType(MediaType.APPLICATION_JSON)
                .bodyValue(Map.of("caption", "Intentando editar post ajeno"))
                .exchange()
                .expectStatus().isForbidden()
                .expectBody()
                .jsonPath("$.status").isEqualTo(403);
    }

    @Test
    void duplicateLikeMapsTo409Conflict() {
        webTestClient.post()
                .uri("/social/posts/{postId}/likes", POST_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isEqualTo(HttpStatus.CONFLICT)
                .expectBody()
                .jsonPath("$.status").isEqualTo(409);
    }

    @Test
    void createAndDeleteCommentSucceed() {
        webTestClient.post()
                .uri("/social/posts/{postId}/comments", POST_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .contentType(MediaType.APPLICATION_JSON)
                .bodyValue(Map.of("content", "Increíble foto"))
                .exchange()
                .expectStatus().isCreated()
                .expectBody()
                .jsonPath("$.id").isEqualTo(COMMENT_ID.toString())
                .jsonPath("$.authorUsername").isEqualTo("camila_foto");

        webTestClient.delete()
                .uri("/social/comments/{commentId}", COMMENT_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isNoContent();
    }

    @Test
    void followSelfReturns400BadRequest() {
        webTestClient.post()
                .uri("/social/profile/{profileId}/follow", USER_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isBadRequest();
    }

    @Test
    void followAndUnfollowOtherProfileSucceed() {
        webTestClient.post()
                .uri("/social/profile/{profileId}/follow", OTHER_USER_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isNoContent();

        webTestClient.delete()
                .uri("/social/profile/{profileId}/follow", OTHER_USER_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isNoContent();
    }

    @Test
    void getStoriesFiltersBySelfAndFollowedUsers() {
        webTestClient.get()
                .uri("/social/stories")
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isOk()
                .expectBody()
                .jsonPath("$[0].id").isEqualTo(STORY_ID.toString())
                .jsonPath("$[0].authorUsername").isEqualTo("mateo");

        assertThat(stubRouter.lastRequest.get().url().getQuery())
                .contains(USER_ID.toString())
                .contains(OTHER_USER_ID.toString());
    }

    @Test
    void getStoriesIncludesViewerReactionAndReactionsList() {
        webTestClient.get()
                .uri("/social/stories")
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isOk()
                .expectBody()
                .jsonPath("$[0].myReaction").isEqualTo("🔥")
                .jsonPath("$[0].reactions[0].emoji").isEqualTo("🔥")
                .jsonPath("$[0].reactions[0].username").isEqualTo("camila_foto");

        assertThat(stubRouter.lastRequest.get().url().getQuery()).contains("story_reactions(");
    }

    @Test
    void reactToStoryUpsertsReaction() {
        webTestClient.put()
                .uri("/social/stories/{id}/reaction", STORY_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .bodyValue(Map.of("emoji", "😂"))
                .exchange()
                .expectStatus().isNoContent();

        var request = stubRouter.lastRequest.get();
        assertThat(request.method()).isEqualTo(HttpMethod.POST);
        assertThat(request.url().getPath()).endsWith("/story_reactions");
        assertThat(request.url().getQuery()).contains("on_conflict=story_id,user_id");
        assertThat(request.headers().getFirst("Prefer")).contains("resolution=merge-duplicates");
    }

    @Test
    void reactWithEmojiOutsideCatalogReturns400() {
        webTestClient.put()
                .uri("/social/stories/{id}/reaction", STORY_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .bodyValue(Map.of("emoji", "💩"))
                .exchange()
                .expectStatus().isBadRequest();
    }

    @Test
    void reactToOwnStoryReturns400() {
        webTestClient.put()
                .uri("/social/stories/{id}/reaction", OWN_STORY_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .bodyValue(Map.of("emoji", "❤️"))
                .exchange()
                .expectStatus().isBadRequest();
    }

    @Test
    void reactToMissingOrExpiredStoryReturns404() {
        webTestClient.put()
                .uri("/social/stories/{id}/reaction", MISSING_STORY_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .bodyValue(Map.of("emoji", "❤️"))
                .exchange()
                .expectStatus().isNotFound();
    }

    @Test
    void removeReactionDeletesOnlyOwnReaction() {
        webTestClient.delete()
                .uri("/social/stories/{id}/reaction", STORY_ID)
                .header("X-User-Id", USER_ID.toString())
                .header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange()
                .expectStatus().isNoContent();

        var request = stubRouter.lastRequest.get();
        assertThat(request.method()).isEqualTo(HttpMethod.DELETE);
        assertThat(request.url().getQuery())
                .contains("story_id=eq." + STORY_ID)
                .contains("user_id=eq." + USER_ID);
    }
}
