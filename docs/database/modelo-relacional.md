<!--
Capa: Infrastructure (Persistencia)
Responsabilidad: Diagrama y descripción del modelo relacional de UPSGlam en
  PostgreSQL de Supabase: tablas, claves, relaciones, restricciones y permisos.
Regla de Dependencia: Refleja el estado final tras aplicar en orden
  docs/database/migrations/001 a 005 y seed.sql (fuente de verdad).
-->
# Modelo relacional (Supabase PostgreSQL)

Estado final después de aplicar `001_initial_schema.sql` → `006_story_reactions.sql` y `seed.sql`.
La imagen [`modelo-relacional.png`](modelo-relacional.png) es el mismo diagrama, exportado para el informe.

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "1 a 1 (trigger on_auth_user_created)"
    PROFILES ||--o{ PROCESSING_REQUESTS : "solicita"
    FILTERS ||--o{ PROCESSING_REQUESTS : "aplica"
    PROCESSING_REQUESTS ||--o| GPU_METRICS : "mide"
    PROFILES ||--o{ POSTS : "publica"
    PROCESSING_REQUESTS |o--o{ POSTS : "origen de la imagen"
    PROFILES ||--o{ STORIES : "publica 24 h"
    PROCESSING_REQUESTS |o--o{ STORIES : "origen de la imagen"
    POSTS ||--o{ COMMENTS : "recibe"
    PROFILES ||--o{ COMMENTS : "escribe"
    POSTS ||--o{ LIKES : "recibe"
    PROFILES ||--o{ LIKES : "da"
    PROFILES ||--o{ FOLLOWS : "sigue (follower_id)"
    PROFILES ||--o{ FOLLOWS : "es seguido (following_id)"
    STORIES ||--o{ STORY_REACTIONS : "recibe"
    PROFILES ||--o{ STORY_REACTIONS : "reacciona"

    AUTH_USERS {
        uuid id PK "gestionado por Supabase Auth"
        text email "contraseña: solo Supabase Auth"
    }
    PROFILES {
        uuid id PK, FK "auth.users.id ON DELETE CASCADE"
        varchar username UK "NOT NULL, max 50"
        text bio
        text avatar_url
        int followers_count "trigger, NOT NULL"
        int following_count "trigger, NOT NULL"
        timestamptz created_at
        timestamptz updated_at
    }
    FILTERS {
        varchar code PK "MEDIA, NITIDEZ, LAPLACIANO, UPS_IDENTITY, EXTRA_1, EXTRA_2"
        varchar display_name "NOT NULL"
        text description "NOT NULL"
        int default_kernel_size
        boolean supports_intensity
        boolean is_active
    }
    PROCESSING_REQUESTS {
        uuid id PK "= X-Request-Id en los logs GPU"
        uuid user_id FK "profiles ON DELETE CASCADE"
        varchar filter_code FK "filters.code"
        varchar status "CHECK QUEUED|PROCESSING|COMPLETED|FAILED"
        jsonb parameters "kernelSize / intensity efectivos"
        text original_image_url "bucket privado upsglam-originals"
        text processed_image_url "bucket público upsglam-images"
        varchar error_code
        text error_message
        timestamptz created_at
        timestamptz completed_at
    }
    GPU_METRICS {
        uuid processing_request_id PK, FK "ON DELETE CASCADE (1 a 0..1)"
        int image_width "NOT NULL"
        int image_height "NOT NULL"
        varchar block_dim "NOT NULL, p. ej. 16x16x1"
        varchar grid_dim "NOT NULL, p. ej. 80x45x1"
        bigint total_threads "NOT NULL"
        float kernel_time_ms "NOT NULL, eventos CUDA"
        float transfer_time_ms
        float queue_wait_ms
        varchar device_name
        timestamptz recorded_at
    }
    POSTS {
        uuid id PK
        uuid user_id FK "profiles ON DELETE CASCADE"
        uuid processing_request_id FK "ON DELETE SET NULL"
        text image_url "NOT NULL"
        text caption
        timestamptz created_at
        timestamptz updated_at
    }
    STORIES {
        uuid id PK
        uuid user_id FK "profiles ON DELETE CASCADE"
        uuid processing_request_id FK "ON DELETE SET NULL"
        text image_url "NOT NULL"
        text caption
        timestamptz created_at
        timestamptz expires_at "DEFAULT now() + 24 h"
    }
    COMMENTS {
        uuid id PK
        uuid post_id FK "posts ON DELETE CASCADE"
        uuid user_id FK "profiles ON DELETE CASCADE"
        text content "NOT NULL"
        timestamptz created_at
    }
    LIKES {
        uuid post_id PK, FK "posts ON DELETE CASCADE"
        uuid user_id PK, FK "profiles ON DELETE CASCADE"
        timestamptz created_at
    }
    STORY_REACTIONS {
        uuid story_id PK, FK "stories ON DELETE CASCADE"
        uuid user_id PK, FK "profiles ON DELETE CASCADE"
        varchar emoji "CHECK catálogo de 8 emojis"
        timestamptz created_at
    }
    FOLLOWS {
        uuid follower_id PK, FK "profiles ON DELETE CASCADE"
        uuid following_id PK, FK "profiles ON DELETE CASCADE"
        timestamptz created_at "CHECK follower_id <> following_id"
    }
```

## Relaciones y restricciones de integridad

| Tabla | Clave primaria | Claves foráneas y reglas | Otras restricciones |
|---|---|---|---|
| `profiles` | `id` | `id → auth.users(id)` **CASCADE** | `username` UNIQUE NOT NULL; contadores mantenidos por trigger (`005`) |
| `filters` | `code` | — | catálogo de los 6 filtros (`seed.sql`) |
| `processing_requests` | `id` | `user_id → profiles` **CASCADE**; `filter_code → filters` (RESTRICT) | `status` CHECK en {QUEUED, PROCESSING, COMPLETED, FAILED} |
| `gpu_metrics` | `processing_request_id` | `→ processing_requests` **CASCADE** (relación 1 a 0..1) | bloque, grid, hilos y tiempo de kernel NOT NULL: solo existe si el kernel se lanzó |
| `posts` | `id` | `user_id → profiles` **CASCADE**; `processing_request_id → processing_requests` **SET NULL** | `image_url` NOT NULL |
| `stories` | `id` | igual que `posts` | `expires_at` = creación + 24 h |
| `comments` | `id` | `post_id → posts` **CASCADE**; `user_id → profiles` **CASCADE** | `content` NOT NULL |
| `likes` | (`post_id`, `user_id`) | ambas **CASCADE** | la PK compuesta impide likes duplicados |
| `story_reactions` | (`story_id`, `user_id`) | ambas **CASCADE** | una reacción por usuario e historia (upsert); `emoji` CHECK en {❤️, 😂, 😮, 😢, 😡, 👏, 🔥, 😍} |
| `follows` | (`follower_id`, `following_id`) | ambas → `profiles` **CASCADE** | `CHECK (follower_id <> following_id)`; PK compuesta sin duplicados |

Las contraseñas y la autenticación son responsabilidad de **Supabase Auth** (`auth.users`); el modelo propio solo guarda el perfil.
Al borrar un usuario se eliminan en cascada su perfil, historial, métricas, publicaciones, historias, comentarios, likes y seguimientos.

## Permisos (Row Level Security)

RLS está activo en todas las tablas. Los microservicios usan el JWT del usuario, salvo `ms-processing`, que escribe el historial con la *service role*.

| Tabla | Lectura | Escritura |
|---|---|---|
| `profiles` | cualquier usuario autenticado | `UPDATE` solo el dueño (`auth.uid() = id`) |
| `filters` | autenticados, solo filtros activos (`is_active`) | nadie (solo migraciones) |
| `processing_requests` | **solo el dueño** | nadie con JWT de usuario: solo `ms-processing` (service role), para que un usuario no pueda fabricar historial (`002`, `003`) |
| `gpu_metrics` | el dueño, o cualquiera si el resultado está publicado en un post | solo `ms-processing` (service role) |
| `posts` | cualquier usuario autenticado | `INSERT` / `UPDATE` / `DELETE` solo el dueño |
| `stories` | autenticados, solo si `expires_at > now()` | `INSERT` / `DELETE` solo el dueño |
| `comments`, `likes` | cualquier usuario autenticado | `INSERT` / `DELETE` solo el dueño |
| `story_reactions` | quien reaccionó y el autor de la historia | `INSERT` / `UPDATE` / `DELETE` solo la propia, en historias ajenas y vigentes |
| `follows` | cualquier usuario autenticado | `INSERT` / `DELETE` solo el seguidor |

### Storage

| Bucket | Tipo | Contenido | Permisos |
|---|---|---|---|
| `upsglam-images` | público | resultados `{userId}/processed/{jobId}.png`, avatares `{userId}/avatars/…` | lectura pública; subir, actualizar o borrar solo en la carpeta propia (`foldername[1] = auth.uid()`) |
| `upsglam-originals` | privado | originales `{userId}/{jobId}.{ext}` | lectura solo del dueño mediante URL firmada (`SIGNED_URL_TTL_SECONDS`); escribe `ms-processing` |

Ningún usuario puede sobrescribir ni borrar imágenes de otro: la primera carpeta de la ruta debe coincidir con su `auth.uid()`.
