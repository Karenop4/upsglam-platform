package ec.edu.ups.social.infrastructure.adapter.in.web;

import ec.edu.ups.social.infrastructure.config.AuthContextHolder;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.UUID;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.core.io.buffer.DataBuffer;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ServerWebExchange;
import org.springframework.web.server.WebFilter;
import org.springframework.web.server.WebFilterChain;
import reactor.core.publisher.Mono;

/**
 * Capa: Infrastructure (Inbound Web Filter)
 * Responsabilidad: Garantizar que toda petición a /social/** traiga los headers
 *   propagados por el API Gateway (X-User-Id válido y Authorization Bearer) y
 *   colocar Authorization en el Reactor Context para los adaptadores PostgREST.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class AuthContextWebFilter implements WebFilter {

    public static final String USER_ID_HEADER = "X-User-Id";
    private static final String SOCIAL_PREFIX = "/social";

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, WebFilterChain chain) {
        String path = exchange.getRequest().getPath().value();
        if (!path.startsWith(SOCIAL_PREFIX)) {
            return chain.filter(exchange);
        }

        String userIdRaw = exchange.getRequest().getHeaders().getFirst(USER_ID_HEADER);
        String authHeader = exchange.getRequest().getHeaders().getFirst(HttpHeaders.AUTHORIZATION);

        if (userIdRaw == null || userIdRaw.isBlank() || !isValidUuid(userIdRaw)) {
            return writeUnauthorized(exchange, "Header X-User-Id ausente o inválido");
        }
        if (authHeader == null || !authHeader.startsWith("Bearer ") || authHeader.length() <= 7) {
            return writeUnauthorized(exchange, "Header Authorization Bearer ausente o inválido");
        }

        return chain.filter(exchange)
                .contextWrite(ctx -> AuthContextHolder.withAuthorization(ctx, authHeader));
    }

    private static boolean isValidUuid(String value) {
        try {
            UUID.fromString(value.trim());
            return true;
        } catch (IllegalArgumentException ex) {
            return false;
        }
    }

    private static Mono<Void> writeUnauthorized(ServerWebExchange exchange, String message) {
        exchange.getResponse().setStatusCode(HttpStatus.UNAUTHORIZED);
        exchange.getResponse().getHeaders().setContentType(MediaType.APPLICATION_JSON);
        String path = exchange.getRequest().getPath().value();
        String json = """
                {"timestamp":"%s","status":401,"error":"Unauthorized","message":"%s","path":"%s"}
                """.formatted(Instant.now().toString(), escapeJson(message), escapeJson(path));
        DataBuffer buffer = exchange.getResponse().bufferFactory()
                .wrap(json.getBytes(StandardCharsets.UTF_8));
        return exchange.getResponse().writeWith(Mono.just(buffer));
    }

    private static String escapeJson(String value) {
        return value.replace("\\", "\\\\").replace("\"", "\\\"");
    }
}
