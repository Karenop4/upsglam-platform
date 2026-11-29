package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.util.UUID;

public record PostRequestDto(
        UUID processingRequestId,
        @NotBlank(message = "imageUrl es obligatorio")
        @Size(max = 2048, message = "imageUrl supera la longitud máxima permitida")
        String imageUrl,
        @Size(max = 1000, message = "El caption no puede superar los 1000 caracteres")
        String caption
) {
}
