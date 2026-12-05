"""
Capa: Documentación (diagrama del modelo relacional)
Responsabilidad: Dibujar modelo-relacional.png (mismo contenido que el bloque
  Mermaid de modelo-relacional.md) con matplotlib, sin dependencias externas.
Uso: python docs/database/render_modelo.py
"""
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch  # noqa: E402

AZUL, DORADO = "#002855", "#F2A900"

# nombre: (x, y_superior, [(columna, tipo, marca)])
TABLES = {
    "auth.users": (0.0, 15.2, [("id", "uuid", "PK"), ("email", "text", ""), ("(contraseña en Supabase Auth)", "", "")]),
    "profiles": (5.9, 16.0, [("id", "uuid", "PK FK"), ("username", "varchar(50)", "UK"), ("bio", "text", ""),
                             ("avatar_url", "text", ""), ("followers_count", "int", ""), ("following_count", "int", ""),
                             ("created_at", "timestamptz", ""), ("updated_at", "timestamptz", "")]),
    "follows": (11.8, 16.0, [("follower_id", "uuid", "PK FK"), ("following_id", "uuid", "PK FK"), ("created_at", "timestamptz", ""),
                             ("CHECK follower ≠ following", "", "")]),
    "filters": (0.0, 9.6, [("code", "varchar(32)", "PK"), ("display_name", "varchar(80)", ""), ("description", "text", ""),
                           ("default_kernel_size", "int", ""), ("supports_intensity", "bool", ""), ("is_active", "bool", "")]),
    "processing_requests": (5.9, 9.6, [("id", "uuid", "PK"), ("user_id", "uuid", "FK"), ("filter_code", "varchar(32)", "FK"),
                                       ("status", "varchar(20)", "CHECK"), ("parameters", "jsonb", ""),
                                       ("original_image_url", "text", ""), ("processed_image_url", "text", ""),
                                       ("error_code", "varchar(40)", ""), ("error_message", "text", ""),
                                       ("created_at", "timestamptz", ""), ("completed_at", "timestamptz", "")]),
    "gpu_metrics": (0.0, 4.4, [("processing_request_id", "uuid", "PK FK"), ("image_width", "int", ""), ("image_height", "int", ""),
                               ("block_dim", "varchar(32)", ""), ("grid_dim", "varchar(32)", ""), ("total_threads", "bigint", ""),
                               ("kernel_time_ms", "float8", ""), ("transfer_time_ms", "float8", ""), ("queue_wait_ms", "float8", ""),
                               ("device_name", "varchar(100)", "")]),
    "posts": (11.8, 10.8, [("id", "uuid", "PK"), ("user_id", "uuid", "FK"), ("processing_request_id", "uuid", "FK"),
                           ("image_url", "text", ""), ("caption", "text", ""), ("created_at", "timestamptz", ""), ("updated_at", "timestamptz", "")]),
    "stories": (11.8, 5.2, [("id", "uuid", "PK"), ("user_id", "uuid", "FK"), ("processing_request_id", "uuid", "FK"),
                            ("image_url", "text", ""), ("caption", "text", ""), ("created_at", "timestamptz", ""),
                            ("expires_at", "timestamptz", "+24 h")]),
    "comments": (17.7, 12.6, [("id", "uuid", "PK"), ("post_id", "uuid", "FK"), ("user_id", "uuid", "FK"),
                              ("content", "text", ""), ("created_at", "timestamptz", "")]),
    "likes": (17.7, 8.2, [("post_id", "uuid", "PK FK"), ("user_id", "uuid", "PK FK"), ("created_at", "timestamptz", "")]),
    "story_reactions": (17.7, 4.2, [("story_id", "uuid", "PK FK"), ("user_id", "uuid", "PK FK"),
                                    ("emoji", "varchar(16)", "CHECK"), ("created_at", "timestamptz", "")]),
}
W, ROW, HEAD = 5.3, 0.42, 0.55

# (origen, destino, etiqueta, regla ON DELETE)  origen = lado "1", destino = lado "N"
RELS = [
    ("auth.users", "profiles", "1 : 1", "CASCADE"),
    ("profiles", "follows", "1 : N  (×2)", "CASCADE"),
    ("profiles", "processing_requests", "1 : N", "CASCADE"),
    ("filters", "processing_requests", "1 : N", "RESTRICT"),
    ("processing_requests", "gpu_metrics", "1 : 0..1", "CASCADE"),
    ("profiles", "posts", "1 : N", "CASCADE"),
    ("processing_requests", "posts", "0..1 : N", "SET NULL"),
    ("processing_requests", "stories", "0..1 : N", "SET NULL"),
    ("posts", "comments", "1 : N", "CASCADE"),
    ("posts", "likes", "1 : N", "CASCADE"),
    ("profiles", "comments", "1 : N", "CASCADE"),
    ("profiles", "likes", "1 : N", "CASCADE", 0.2),
    ("stories", "story_reactions", "1 : N", "CASCADE"),
    ("profiles", "story_reactions", "1 : N", "CASCADE", 0.8),
]


def box(name):
    x, top, cols = TABLES[name]
    h = HEAD + ROW * len(cols)
    return x, top - h, W, h


def anchor(a, b):
    """Punto medio del borde de `a` más cercano a `b`."""
    ax, ay, aw, ah = box(a)
    bx, by, bw, bh = box(b)
    acx, acy, bcx, bcy = ax + aw / 2, ay + ah / 2, bx + bw / 2, by + bh / 2
    if abs(bcx - acx) > aw / 2 + 0.3:
        return (ax + aw if bcx > acx else ax, min(max(bcy, ay + 0.3), ay + ah - 0.3))
    return (acx, ay + ah if bcy > acy else ay)


def main():
    fig, ax = plt.subplots(figsize=(24, 17))
    ax.set_xlim(-0.5, 23.4)
    ax.set_ylim(-1.5, 17.2)
    ax.axis("off")
    ax.set_title("UPSGlam · Modelo relacional (Supabase PostgreSQL, migraciones 001–006)", fontsize=18, color=AZUL, pad=14)

    for a, b, label, rule, *frac in RELS:
        f = frac[0] if frac else 0.5
        (x1, y1), (x2, y2) = anchor(a, b), anchor(b, a)
        ax.annotate("", xy=(x2, y2), xytext=(x1, y1),
                    arrowprops=dict(arrowstyle="-|>", color="#555", lw=1.3, shrinkA=0, shrinkB=0,
                                    connectionstyle="arc3,rad=0.06"), zorder=1)
        ax.text(x1 + (x2 - x1) * f, y1 + (y2 - y1) * f, f"{label}\n{rule}", fontsize=8.5, ha="center", va="center", zorder=5,
                bbox=dict(boxstyle="round,pad=0.2", fc="white", ec="#bbb", lw=0.6))

    for name, (x, top, cols) in TABLES.items():
        bx, by, bw, bh = box(name)
        ax.add_patch(FancyBboxPatch((bx, by), bw, bh, boxstyle="round,pad=0.02,rounding_size=0.12",
                                    fc="white", ec=AZUL, lw=1.8, zorder=2))
        ax.add_patch(FancyBboxPatch((bx, top - HEAD), bw, HEAD, boxstyle="round,pad=0.02,rounding_size=0.12",
                                    fc=AZUL, ec=AZUL, lw=1.8, zorder=3))
        ax.text(bx + bw / 2, top - HEAD / 2, name, color="white", fontsize=12, fontweight="bold",
                ha="center", va="center", zorder=4)
        for i, (col, typ, mark) in enumerate(cols):
            y = top - HEAD - ROW * (i + 0.5)
            ax.text(bx + 0.12, y, col, fontsize=9.5, va="center", zorder=4,
                    fontweight="bold" if "PK" in mark else "normal", fontstyle="italic" if not typ else "normal")
            ax.text(bx + bw - 2.15, y, typ, fontsize=8.5, va="center", color="#555", zorder=4)
            if mark:
                ax.text(bx + bw - 0.1, y, mark, fontsize=7.5, va="center", ha="right", zorder=4,
                        color=DORADO if "PK" in mark else "#1f5aa6", fontweight="bold")

    ax.text(-0.3, -1.1, "PK = clave primaria · FK = clave foránea · UK = única · flechas: lado 1 → lado N, con su regla ON DELETE. "
            "RLS activo en todas las tablas (ver modelo-relacional.md).", fontsize=10, color="#333")
    out = Path(__file__).with_name("modelo-relacional.png")
    fig.savefig(out, dpi=110, bbox_inches="tight", facecolor="white")
    print(f"Diagrama escrito en {out}")


if __name__ == "__main__":
    main()
