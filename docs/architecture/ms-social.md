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
| `POST` | `/social/profile/{profileId}/follow` | `/api/v1/social/profile/{profileId}/follow` | Seguir a un usuario, idempotente (`204` / `400` si es uno mismo / `404`) |
| `DELETE` | `/social/profile/{profileId}/follow` | `/api/v1/social/profile/{profileId}/follow` | Dejar de seguir, idempotente (`204`) |
| `GET` | `/social/profile/{profileId}/followers?limit=20&offset=0` | `/api/v1/social/profile/{profileId}/followers` | Seguidores (`limit` 1–50) |
| `GET` | `/social/profile/{profileId}/following?limit=20&offset=0` | `/api/v1/social/profile/{profileId}/following` | Perfiles seguidos (`limit` 1–50) |
| `GET` | `/social/stories?limit=50` | `/api/v1/social/stories` | Historias activas (24 h) propias y de quienes sigo (`limit` 1–100) |
| `POST` | `/social/stories` | `/api/v1/social/stories` | Publicar historia (`201`; `imageUrl` http(s), `caption` ≤ 300) |
| `DELETE` | `/social/stories/{storyId}` | `/api/v1/social/stories/{storyId}` | Eliminar historia propia (`204` / `403` / `404`) |
| `PUT` | `/social/stories/{storyId}/reaction` | `/api/v1/social/stories/{storyId}/reaction` | Reaccionar con un emoji del catálogo; reemplaza la anterior (`204` / `400` emoji inválido o historia propia / `404` vencida) |
| `DELETE` | `/social/stories/{storyId}/reaction` | `/api/v1/social/stories/{storyId}/reaction` | Quitar la reacción propia, idempotente (`204`) |

Las tablas `stories`, `follows` y `story_reactions` se crean con `004_stories.sql`, `005_follows.sql` y `006_story_reactions.sql`. `GET /social/stories` incluye `myReaction` y `reactions`: por RLS, el autor ve todas las reacciones de su historia y los demás solo la propia. Los contadores `followers_count` y `following_count` de `profiles` se mantienen con triggers, y la política RLS de `stories` oculta las historias vencidas aunque no se filtre en la consulta.

## 3. Detalles clave de PostgREST + RLS

- **Embedded Resources con desambiguación de FK:** como entre `posts` y `profiles` existen dos relaciones (la directa `posts_user_id_fkey` y la indirecta vía `likes`), las consultas usan `profiles!posts_user_id_fkey(username,avatar_url)` y `profiles!comments_user_id_fkey(username,avatar_url)` para evitar `PGRST201` y eliminar consultas N+1.
- **Semántica real `403` vs `404`:** en `PATCH` y `DELETE` se envía `Prefer: return=representation`. Si PostgREST devuelve `[]` por RLS o inexistencia, el caso de uso verifica existencia para responder `403 Forbidden` (recurso ajeno) o `404 Not Found`.
- **Traducción homogénea de errores (`GlobalExceptionHandler` + `PostgrestErrorMapper`):** devuelve el mismo esquema JSON `ApiErrorResponse` (`timestamp`, `status`, `error`, `message`, `path`) que `api-gateway`, mapeando códigos PostgreSQL (`23505` → `409`, `42501` → `403`, `23503` → `404`).

## 4. Pruebas

```bash
cd services/ms-social
./mvnw test
```

Incluye 16 pruebas de integración con `WebTestClient` y PostgREST stubbed (`MsSocialApplicationTests`) que validan `/actuator/health`, rechazo `401` sin headers del Gateway, propagación del JWT, mapeo del feed enriquecido, `403` al editar post ajeno, `409` en like duplicado, alta/baja de comentarios, `400` al seguirse a uno mismo, seguir/dejar de seguir, el filtrado de historias por usuarios seguidos y las reacciones a historias (catálogo, historia propia, historia vencida, upsert y borrado).
