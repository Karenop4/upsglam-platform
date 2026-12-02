package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.util.UUID;

public record StoryRequestDto(
        UUID processingRequestId,
        @NotBlank(message = "imageUrl es obligatorio")
        @Size(max = 2048, message = "imageUrl supera la longitud máxima permitida")
        String imageUrl,
        @Size(max = 300, message = "El texto de la historia no puede superar los 300 caracteres")
        String caption
) {
}
