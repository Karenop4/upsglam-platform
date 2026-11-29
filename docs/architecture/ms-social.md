<!--
Capa: Infrastructure / Architecture Documentation
Responsabilidad: Documentar la arquitectura hexagonal, persistencia reactiva
  sobre Supabase PostgREST con RLS, endpoints, manejo de errores y pruebas del
  microservicio ms-social.
-->
# Microservicio Social (`services/ms-social`)

Microservicio reactivo responsable de perfiles, búsqueda de usuarios, feed de publicaciones, reacciones (likes) y comentarios. No utiliza JPA ni JDBC: toda la persistencia se realiza de forma no bloqueante vía HTTP contra **Supabase PostgREST** propagando el JWT del usuario para que PostgreSQL aplique **Row Level Security (RLS)**.

| Aspecto | Valor |
|---|---|
| Stack | Java 21 · Spring Boot 4.2 · Spring WebFlux · Bean Validation · Actuator |
| Puerto | `8081` (`SERVER_PORT`, solo expuesto en red Docker `backend`) |
| Persistencia | Supabase PostgREST (`SUPABASE_REST_URL`, `SUPABASE_ANON_KEY` + Bearer JWT) |
| Healthchecks | `/actuator/health`, `/actuator/health/readiness`, `/actuator/health/liveness` |

## 1. Arquitectura Hexagonal

```text
services/ms-social/src/main/java/ec/edu/ups/social/
├── domain/                     # Java puro (cero imports de Spring / HTTP)
│   ├── model/                  # Records: UserProfile, Post, Comment, Like
│   ├── exception/              # DomainValidation, ResourceNotFound, Forbidden, Conflict, Unauthorized, UpstreamPersistence
│   └── port/
│       ├── in/                 # ProfileUseCasePort, PostUseCasePort, InteractionUseCasePort
│       └── out/                # ProfileRepositoryPort, PostRepositoryPort, InteractionRepositoryPort
├── application/usecase/        # Reglas de negocio (@Service): ProfileUseCaseImpl, PostUseCaseImpl, InteractionUseCaseImpl
└── infrastructure/
    ├── config/                 # SupabaseProperties, AuthContextHolder, WebClientConfig
    └── adapter/
        ├── in/web/             # AuthContextWebFilter, Controllers, DTOs, GlobalExceptionHandler
        └── out/persistence/    # PostgrestAdapter*, PostgrestErrorMapper y DTOs snake_case
```

### Propagación del JWT sin contaminar `domain/`
1. `AuthContextWebFilter` intercepta `/social/**`, exige `X-User-Id` (UUID válido) y `Authorization: Bearer ...` (inyectados/validados por el Gateway) y guarda `Authorization` en el **Reactor `Context`**.
2. `WebClientConfig` registra un `ExchangeFilterFunction` que lee `Authorization` del Reactor `Context` y lo adjunta automáticamente a cada llamada saliente hacia PostgREST junto al header `apikey`.
3. Ningún puerto ni caso de uso en `domain/` o `application/` recibe headers HTTP.

## 2. Endpoints expuestos

> El API Gateway recorta el prefijo `/api/v1` antes de reenviar (`GET /api/v1/social/posts` → `GET /social/posts`).

| Método | Ruta interna (`ms-social`) | Ruta pública (`api-gateway`) | Descripción |
|---|---|---|---|
| `GET` | `/social/profile/me` | `/api/v1/social/profile/me` | Perfil del usuario autenticado |
| `PATCH` | `/social/profile/me` | `/api/v1/social/profile/me` | Actualización parcial (`username`, `bio`, `avatarUrl`) |
| `GET` | `/social/profile/search?q=&limit=20` | `/api/v1/social/profile/search` | Búsqueda de perfiles por `username` (`ilike`) |
| `GET` | `/social/profile/{profileId}` | `/api/v1/social/profile/{profileId}` | Perfil público de un usuario |
| `GET` | `/social/posts?userId=&limit=20&offset=0` | `/api/v1/social/posts` | Feed cronológico enriquecido (o posts de un usuario) |
| `POST` | `/social/posts` | `/api/v1/social/posts` | Crear publicación (`201 Created`) |
| `PATCH` | `/social/posts/{postId}` | `/api/v1/social/posts/{postId}` | Editar `caption` de publicación propia (`200` / `403` / `404`) |
| `DELETE` | `/social/posts/{postId}` | `/api/v1/social/posts/{postId}` | Eliminar publicación propia (`204` / `403` / `404`) |
| `POST` | `/social/posts/{postId}/likes` | `/api/v1/social/posts/{postId}/likes` | Registrar like (`201` / `409 Conflict` si ya existe) |
| `DELETE` | `/social/posts/{postId}/likes` | `/api/v1/social/posts/{postId}/likes` | Quitar like propio (`204` / `404`) |
| `GET` | `/social/posts/{postId}/comments` | `/api/v1/social/posts/{postId}/comments` | Listar comentarios con datos del autor |
| `POST` | `/social/posts/{postId}/comments` | `/api/v1/social/posts/{postId}/comments` | Agregar comentario (`201 Created`) |
| `DELETE` | `/social/comments/{commentId}` | `/api/v1/social/comments/{commentId}` | Eliminar comentario propio (`204` / `403` / `404`) |

## 3. Detalles clave de PostgREST + RLS

- **Embedded Resources con desambiguación de FK:** como entre `posts` y `profiles` existen dos relaciones (la directa `posts_user_id_fkey` y la indirecta vía `likes`), las consultas usan `profiles!posts_user_id_fkey(username,avatar_url)` y `profiles!comments_user_id_fkey(username,avatar_url)` para evitar `PGRST201` y eliminar consultas N+1.
- **Semántica real `403` vs `404`:** en `PATCH` y `DELETE` se envía `Prefer: return=representation`. Si PostgREST devuelve `[]` por RLS o inexistencia, el caso de uso verifica existencia para responder `403 Forbidden` (recurso ajeno) o `404 Not Found`.
- **Traducción homogénea de errores (`GlobalExceptionHandler` + `PostgrestErrorMapper`):** devuelve el mismo esquema JSON `ApiErrorResponse` (`timestamp`, `status`, `error`, `message`, `path`) que `api-gateway`, mapeando códigos PostgreSQL (`23505` → `409`, `42501` → `403`, `23503` → `404`).

## 4. Pruebas

```bash
cd services/ms-social
./mvnw test
```

Incluye 7 pruebas de integración con `WebTestClient` y PostgREST stubbed (`MsSocialApplicationTests`) que validan `/actuator/health`, rechazo `401` sin headers del Gateway, propagación del JWT, mapeo del feed enriquecido, `403` al editar post ajeno, `409` en like duplicado y alta/baja de comentarios.
