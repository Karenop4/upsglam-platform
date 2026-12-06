/**
 * Capa: Testing (Integration)
 * Responsabilidad: Verificar ms-processing de extremo a extremo con Spring Boot
 *   real y stubs HTTP de ms-gpu-pycuda, PostgREST y Supabase Storage
 *   (ExchangeFunction): flujo completo, validaciones previas, rechazo 429 con
 *   job FAILED, autenticación, historial y 404.
 */
package ec.edu.ups.processing;

import static org.assertj.core.api.Assertions.assertThat;

import ec.edu.ups.processing.infrastructure.config.WebClientConfig;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webtestclient.autoconfigure.AutoConfigureWebTestClient;
import org.springframework.context.annotation.Bean;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.core.io.buffer.DefaultDataBufferFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.client.MultipartBodyBuilder;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.reactive.server.WebTestClient;
import org.springframework.web.reactive.function.BodyInserters;
import org.springframework.web.reactive.function.client.ClientRequest;
import org.springframework.web.reactive.function.client.ClientResponse;
import org.springframework.web.reactive.function.client.ExchangeFunction;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@AutoConfigureWebTestClient
@TestPropertySource(properties = {
        "spring.main.allow-bean-definition-overriding=true",
        "upsglam.supabase.rest-url=http://rest.test/rest/v1",
        "upsglam.supabase.storage-url=http://storage.test/storage/v1",
        "upsglam.supabase.anon-key=test-anon",
        "upsglam.supabase.service-role-key=test-service",
        "upsglam.gpu.base-url=http://gpu.test"
})
class MsProcessingApplicationTests {

    static final UUID USER = UUID.fromString("11111111-1111-1111-1111-111111111111");
    static final UUID HISTORY_JOB = UUID.fromString("22222222-2222-2222-2222-222222222222");
    static final String BEARER = "Bearer user-jwt";
    static final byte[] PNG = {(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 'I', 'H', 'D', 'R'};

    static final String CATALOG = """
            [{"code":"EXTRA_2","displayName":"Pixel Art","description":"d","kind":"REDUCTION_AND_COLOR_QUANTIZATION",
              "parameters":[{"name":"kernelSize","type":"int","default":32,"min":16,"max":128,
                             "allowedValues":[16,24,32,48,64,96,128],"description":"N"}]},
             {"code":"LAPLACIANO","displayName":"Laplaciano","description":"d","kind":"CONVOLUTION","parameters":[]}]
            """;

    static final String METRICS = """
            {"imageWidth":640,"imageHeight":480,"blockDim":{"x":16,"y":16,"z":1},"gridDim":{"x":32,"y":24,"z":1},
             "totalThreads":196608,"kernelTimeMs":0.33,"transferTimeMs":0.7,"queueWaitMs":1.5,"deviceName":"FakeGPU"}""";

    @Autowired
    WebTestClient client;

    @Autowired
    StubRouter stub;

    @TestConfiguration
    static class Stubs {
        @Bean
        StubRouter stubRouter() {
            return new StubRouter();
        }

        @Bean(WebClientConfig.GPU)
        WebClient gpuWebClient(StubRouter r) {
            return WebClient.builder().baseUrl("http://gpu.test").exchangeFunction(r).build();
        }

        @Bean(WebClientConfig.SUPABASE_SERVICE)
        WebClient supabaseServiceWebClient(StubRouter r) {
            return WebClient.builder().baseUrl("http://rest.test/rest/v1").exchangeFunction(r).build();
        }

        @Bean(WebClientConfig.SUPABASE_USER)
        WebClient supabaseUserWebClient(StubRouter r) {
            return WebClient.builder().baseUrl("http://user-rest.test/rest/v1")
                    .filter(WebClientConfig.propagateAuthorizationHeader()).exchangeFunction(r).build();
        }

        @Bean(WebClientConfig.STORAGE)
        WebClient storageWebClient(StubRouter r) {
            return WebClient.builder().baseUrl("http://storage.test/storage/v1").exchangeFunction(r).build();
        }
    }

    /** Simula ms-gpu-pycuda, PostgREST y Storage, y registra cada llamada. */
    static class StubRouter implements ExchangeFunction {
        final List<String> calls = new CopyOnWriteArrayList<>();
        final AtomicReference<String> gpuRequestId = new AtomicReference<>();
        final AtomicReference<String> userReadAuth = new AtomicReference<>();
        volatile HttpStatus gpuStatus = HttpStatus.OK;

        @Override
        public Mono<ClientResponse> exchange(ClientRequest request) {
            String host = request.url().getHost();
            String path = request.url().getRawPath();
            String query = request.url().getRawQuery() == null ? "" : "?" + request.url().getRawQuery();
            calls.add(request.method() + " " + host + path + query);
            return Mono.just(route(request, host, request.method(), path));
        }

        private ClientResponse route(ClientRequest req, String host, HttpMethod method, String path) {
            switch (host) {
                case "gpu.test" -> {
                    if (path.equals("/internal/gpu/filters")) {
                        return json(HttpStatus.OK, CATALOG);
                    }
                    if (path.equals("/internal/gpu/process")) {
                        String rid = req.headers().getFirst("X-Request-Id");
                        gpuRequestId.set(rid);
                        if (gpuStatus != HttpStatus.OK) {
                            return json(gpuStatus, """
                                    {"requestId":"%s","status":"FAILED","errorCode":"GPU_QUEUE_FULL",
                                     "message":"Cola de GPU llena","metricsAvailable":false,"gpuMetrics":null}""".formatted(rid));
                        }
                        return json(HttpStatus.OK, """
                                {"requestId":"%s","status":"COMPLETED","filterCode":"EXTRA_2","parameters":{"kernelSize":32},
                                 "gpuMetrics":%s,"result":{"contentType":"image/png","width":640,"height":480,
                                 "sizeBytes":16,"downloadPath":"/internal/gpu/results/%s"}}""".formatted(rid, METRICS, rid));
                    }
                    if (path.startsWith("/internal/gpu/results/")) {
                        return method == HttpMethod.DELETE ? ClientResponse.create(HttpStatus.NO_CONTENT).build()
                                : ClientResponse.create(HttpStatus.OK).header(HttpHeaders.CONTENT_TYPE, "image/png")
                                .body(Flux.just(DefaultDataBufferFactory.sharedInstance.wrap(PNG))).build();
                    }
                }
                case "rest.test" -> {
                    return ClientResponse.create(method == HttpMethod.POST ? HttpStatus.CREATED : HttpStatus.NO_CONTENT)
                            .header(HttpHeaders.CONTENT_TYPE, "application/json").body("[]").build();
                }
                case "user-rest.test" -> {
                    userReadAuth.set(req.headers().getFirst(HttpHeaders.AUTHORIZATION));
                    String query = req.url().getRawQuery();
                    boolean byId = query.matches("(^|.*&)id=eq\\..*");   // no confundir con user_id=eq.
                    if (!byId || query.matches("(^|.*&)id=eq\\." + HISTORY_JOB + ".*")) {
                        return json(HttpStatus.OK, """
                                [{"id":"%s","user_id":"%s","filter_code":"EXTRA_2","status":"COMPLETED",
                                  "original_image_url":"%s/%s.png","processed_image_url":"http://x/p.png",
                                  "error_code":null,"error_message":null,"parameters":{"kernelSize":32},
                                  "created_at":"2026-11-30T10:00:00+00:00","completed_at":"2026-11-30T10:00:01+00:00",
                                  "gpu_metrics":{"image_width":640,"image_height":480,"block_dim":"16x16x1",
                                  "grid_dim":"32x24x1","total_threads":196608,"kernel_time_ms":0.33,
                                  "transfer_time_ms":0.7,"queue_wait_ms":1.5,"device_name":"FakeGPU"}}]"""
                                .formatted(HISTORY_JOB, USER, USER, HISTORY_JOB));
                    }
                    return json(HttpStatus.OK, "[]");
                }
                case "storage.test" -> {
                    if (path.startsWith("/storage/v1/object/sign/")) {
                        return json(HttpStatus.OK, """
                                [{"path":"%s/%s.png","signedURL":"/object/sign/upsglam-originals/%s/%s.png?token=t","error":null}]"""
                                .formatted(USER, HISTORY_JOB, USER, HISTORY_JOB));
                    }
                    return json(HttpStatus.OK, "{\"Key\":\"ok\"}");
                }
                default -> {
                }
            }
            return ClientResponse.create(HttpStatus.NOT_FOUND).build();
        }

        private static ClientResponse json(HttpStatus status, String body) {
            return ClientResponse.create(status).header(HttpHeaders.CONTENT_TYPE, "application/json")
                    .body(Flux.just(DefaultDataBufferFactory.sharedInstance.wrap(body.getBytes(StandardCharsets.UTF_8))))
                    .build();
        }

        boolean called(String prefix) {
            return calls.stream().anyMatch(c -> c.startsWith(prefix));
        }
    }

    @BeforeEach
    void reset() {
        stub.calls.clear();
        stub.gpuStatus = HttpStatus.OK;
    }

    private WebTestClient.ResponseSpec submit(byte[] image, String filterCode, String kernelSize) {
        MultipartBodyBuilder body = new MultipartBodyBuilder();
        body.part("image", new ByteArrayResource(image) {
            @Override
            public String getFilename() {
                return "foto.png";
            }
        }).contentType(MediaType.IMAGE_PNG);
        body.part("filterCode", filterCode);
        if (kernelSize != null) {
            body.part("kernelSize", kernelSize);
        }
        return client.post().uri("/processing/jobs")
                .header("X-User-Id", USER.toString()).header(HttpHeaders.AUTHORIZATION, BEARER)
                .contentType(MediaType.MULTIPART_FORM_DATA)
                .body(BodyInserters.fromMultipartData(body.build()))
                .exchange();
    }

    @Test
    void processesImageEndToEndAndPersistsEveryStep() {
        submit(PNG, "EXTRA_2", "32").expectStatus().isOk()
                .expectBody()
                .jsonPath("$.status").isEqualTo("COMPLETED")
                .jsonPath("$.userId").isEqualTo(USER.toString())
                .jsonPath("$.filterCode").isEqualTo("EXTRA_2")
                .jsonPath("$.parameters.kernelSize").isEqualTo(32)
                .jsonPath("$.gpuMetrics.gridDim.x").isEqualTo(32)
                .jsonPath("$.gpuMetrics.totalThreads").isEqualTo(196608)
                .jsonPath("$.gpuMetrics.kernelTimeMs").isEqualTo(0.33)
                .jsonPath("$.processedImageUrl").value(url -> assertThat((String) url)
                        .startsWith("http://storage.test/storage/v1/object/public/upsglam-images/" + USER + "/processed/"))
                .jsonPath("$.totalTimeMs").exists()
                .jsonPath("$.id").value(id -> assertThat(stub.gpuRequestId.get()).isEqualTo(id));

        String jobId = stub.gpuRequestId.get();
        assertThat(stub.called("POST rest.test/rest/v1/processing_requests")).isTrue();
        assertThat(stub.called("PATCH rest.test/rest/v1/processing_requests?id=eq." + jobId)).isTrue();
        assertThat(stub.called("POST storage.test/storage/v1/object/upsglam-originals/" + USER + "/" + jobId + ".png")).isTrue();
        assertThat(stub.called("GET gpu.test/internal/gpu/results/" + jobId)).isTrue();
        assertThat(stub.called("POST storage.test/storage/v1/object/upsglam-images/" + USER + "/processed/" + jobId + ".png")).isTrue();
        assertThat(stub.called("POST rest.test/rest/v1/gpu_metrics")).isTrue();
        assertThat(stub.calls.stream().filter(c -> c.contains("status=neq.COMPLETED"))).isEmpty(); // nunca marcó FAILED
    }

    /** PNG válido (cabecera real) seguido de relleno hasta {@code size} bytes. */
    private static byte[] pngOfSize(int size) {
        byte[] image = new byte[size];
        System.arraycopy(PNG, 0, image, 0, PNG.length);
        return image;
    }

    @Test
    void acceptsImagesLargerThanSpringBootDefaultOneMegabytePartLimit() {
        // Spring Boot limita por defecto cada parte multipart a 1 MB en disco; una foto
        // de cámara supera ese tamaño y debe procesarse si está bajo GPU_MAX_FILE_SIZE_MB.
        submit(pngOfSize(2 * 1024 * 1024), "EXTRA_2", "32").expectStatus().isOk()
                .expectBody().jsonPath("$.status").isEqualTo("COMPLETED");
    }

    @Test
    void rejectsImagesAboveConfiguredMaxFileSizeWith413() {
        submit(pngOfSize(11 * 1024 * 1024), "EXTRA_2", "32").expectStatus().isEqualTo(413)
                .expectBody().jsonPath("$.errorCode").isEqualTo("IMAGE_TOO_LARGE_BYTES");
        assertThat(stub.called("POST rest.test")).isFalse();
    }

    @Test
    void rejectsNonImageWithoutCreatingJob() {
        submit("esto no es una imagen".getBytes(StandardCharsets.UTF_8), "EXTRA_2", null)
                .expectStatus().isBadRequest()
                .expectBody().jsonPath("$.errorCode").isEqualTo("INVALID_IMAGE").jsonPath("$.jobId").doesNotExist();
        assertThat(stub.called("POST rest.test")).isFalse();
    }

    @Test
    void rejectsUnknownFilterAndInvalidParametersWithoutCreatingJob() {
        submit(PNG, "BLUR", null).expectStatus().isBadRequest()
                .expectBody().jsonPath("$.errorCode").isEqualTo("UNKNOWN_FILTER");
        submit(PNG, "EXTRA_2", "20").expectStatus().isBadRequest()
                .expectBody().jsonPath("$.errorCode").isEqualTo("INVALID_PARAMETERS");
        submit(PNG, "LAPLACIANO", "3").expectStatus().isBadRequest()
                .expectBody().jsonPath("$.errorCode").isEqualTo("INVALID_PARAMETERS");
        submit(PNG, "EXTRA_2", "abc").expectStatus().isBadRequest()
                .expectBody().jsonPath("$.errorCode").isEqualTo("INVALID_PARAMETERS");
        assertThat(stub.called("POST rest.test")).isFalse();
        assertThat(stub.called("POST gpu.test/internal/gpu/process")).isFalse();
    }

    @Test
    void gpuQueueFullReturns429AndMarksJobFailed() {
        stub.gpuStatus = HttpStatus.TOO_MANY_REQUESTS;
        submit(PNG, "EXTRA_2", null).expectStatus().isEqualTo(HttpStatus.TOO_MANY_REQUESTS)
                .expectHeader().valueEquals("Retry-After", "2")
                .expectBody()
                .jsonPath("$.errorCode").isEqualTo("GPU_QUEUE_FULL")
                .jsonPath("$.metricsAvailable").isEqualTo(false)
                .jsonPath("$.jobId").value(id -> assertThat(id).isEqualTo(stub.gpuRequestId.get()));
        assertThat(stub.called("PATCH rest.test/rest/v1/processing_requests?id=eq." + stub.gpuRequestId.get()
                + "&status=neq.COMPLETED")).isTrue();
        assertThat(stub.called("POST rest.test/rest/v1/gpu_metrics")).isFalse(); // sin métricas inventadas
    }

    @Test
    void requiresGatewayIdentityHeaders() {
        client.get().uri("/processing/history").exchange().expectStatus().isUnauthorized();
        client.get().uri("/processing/history").header("X-User-Id", "no-uuid").header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange().expectStatus().isUnauthorized();
    }

    @Test
    void historyIsReadWithUserJwtAndIncludesSignedOriginalAndMetrics() {
        client.get().uri("/processing/history?limit=10")
                .header("X-User-Id", USER.toString()).header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange().expectStatus().isOk()
                .expectBody()
                .jsonPath("$[0].id").isEqualTo(HISTORY_JOB.toString())
                .jsonPath("$[0].originalImageUrl").value(u -> assertThat((String) u).contains("/object/sign/upsglam-originals/"))
                .jsonPath("$[0].gpuMetrics.blockDim.x").isEqualTo(16)
                .jsonPath("$[0].gpuMetrics.gridDim.y").isEqualTo(24);
        assertThat(stub.userReadAuth.get()).isEqualTo(BEARER);
        assertThat(stub.calls.stream().anyMatch(c -> c.contains("user_id=eq." + USER) && c.contains("order=created_at.desc"))).isTrue();
        client.get().uri("/processing/history?limit=500")
                .header("X-User-Id", USER.toString()).header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange().expectStatus().isBadRequest();
    }

    @Test
    void unknownJobReturns404() {
        client.get().uri("/processing/jobs/" + UUID.randomUUID())
                .header("X-User-Id", USER.toString()).header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange().expectStatus().isNotFound()
                .expectBody().jsonPath("$.errorCode").isEqualTo("JOB_NOT_FOUND");
    }

    @Test
    void exposesFilterCatalogWithDefaultField() {
        client.get().uri("/processing/filters")
                .header("X-User-Id", USER.toString()).header(HttpHeaders.AUTHORIZATION, BEARER)
                .exchange().expectStatus().isOk()
                .expectBody()
                .jsonPath("$[0].code").isEqualTo("EXTRA_2")
                .jsonPath("$[0].parameters[0].default").isEqualTo(32.0);
    }
}
