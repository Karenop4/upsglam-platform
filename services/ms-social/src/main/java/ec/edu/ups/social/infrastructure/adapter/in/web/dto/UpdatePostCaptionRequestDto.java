package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public record UpdatePostCaptionRequestDto(
        @NotNull(message = "caption es obligatorio")
        @Size(max = 1000, message = "El caption no puede superar los 1000 caracteres")
        String caption
) {
}
