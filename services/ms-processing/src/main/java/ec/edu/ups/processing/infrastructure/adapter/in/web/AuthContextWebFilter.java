/**
 * Capa: Infrastructure (Inbound Web Filter)
 * Responsabilidad: Exigir en /processing/** los headers propagados por el API
 *   Gateway (X-User-Id = sub del JWT ya validado, y Authorization Bearer) y
 *   colocar Authorization en el Reactor Context para las lecturas con RLS.
 *   El Gateway elimina cualquier X-User-Id enviado por el cliente; este servicio
 *   no es accesible desde fuera de la red de Docker.
 * Regla de Dependencia: Spring WebFlux.
 */
package ec.edu.ups.processing.infrastructure.adapter.in.web;

import ec.edu.ups.processing.infrastructure.config.AuthContextHolder;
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

@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class AuthContextWebFilter implements WebFilter {

    public static final String USER_ID_HEADER = "X-User-Id";
    private static final String PREFIX = "/processing";

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, WebFilterChain chain) {
        if (!exchange.getRequest().getPath().value().startsWith(PREFIX)) {
            return chain.filter(exchange);
        }
        String userId = exchange.getRequest().getHeaders().getFirst(USER_ID_HEADER);
        String auth = exchange.getRequest().getHeaders().getFirst(HttpHeaders.AUTHORIZATION);
        if (userId == null || !isUuid(userId)) {
            return unauthorized(exchange, "Header X-User-Id ausente o inválido");
        }
        if (auth == null || !auth.startsWith("Bearer ") || auth.length() <= 7) {
            return unauthorized(exchange, "Header Authorization Bearer ausente o inválido");
        }
        return chain.filter(exchange).contextWrite(ctx -> AuthContextHolder.withAuthorization(ctx, auth));
    }

    private static boolean isUuid(String value) {
        try {
            UUID.fromString(value.trim());
            return true;
        } catch (IllegalArgumentException ex) {
            return false;
        }
    }

    private static Mono<Void> unauthorized(ServerWebExchange exchange, String message) {
        exchange.getResponse().setStatusCode(HttpStatus.UNAUTHORIZED);
        exchange.getResponse().getHeaders().setContentType(MediaType.APPLICATION_JSON);
        String json = "{\"timestamp\":\"" + Instant.now() + "\",\"status\":401,\"error\":\"Unauthorized\",\"message\":\""
                + message + "\",\"path\":\"" + exchange.getRequest().getPath().value().replace("\"", "") + "\"}";
        DataBuffer buffer = exchange.getResponse().bufferFactory().wrap(json.getBytes(StandardCharsets.UTF_8));
        return exchange.getResponse().writeWith(Mono.just(buffer));
    }
}
