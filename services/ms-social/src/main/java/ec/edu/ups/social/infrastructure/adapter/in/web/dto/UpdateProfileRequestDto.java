package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public record UpdateProfileRequestDto(
        @Pattern(
                regexp = "^[a-zA-Z0-9_]{3,50}$",
                message = "El username debe tener entre 3 y 50 caracteres (letras, números o _)"
        )
        String username,
        @Size(max = 300, message = "La biografía no puede superar los 300 caracteres")
        String bio,
        @Size(max = 2048, message = "avatarUrl supera la longitud máxima permitida")
        String avatarUrl
) {
}
