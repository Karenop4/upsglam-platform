/**
 * Capa: Domain (Model)
 * Responsabilidad: Dimensiones CUDA (x, y, z) de bloque o grid. En la base de
 *   datos se guardan como texto "16x16x1" (gpu_metrics.block_dim / grid_dim).
 * Regla de Dependencia: Java puro.
 */
package ec.edu.ups.processing.domain.model;

public record Dim3(int x, int y, int z) {

    public long volume() {
        return (long) x * y * z;
    }

    public String toDbString() {
        return x + "x" + y + "x" + z;
    }

    public static Dim3 parse(String value) {
        if (value == null) {
            return null;
        }
        String[] parts = value.trim().split("x");
        if (parts.length != 3) {
            throw new IllegalArgumentException("Dim3 inválido: " + value);
        }
        return new Dim3(Integer.parseInt(parts[0]), Integer.parseInt(parts[1]), Integer.parseInt(parts[2]));
    }
}
