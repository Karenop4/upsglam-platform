package ec.edu.ups.social.infrastructure.adapter.in.web.dto;

import jakarta.validation.constraints.NotBlank;

/** Cuerpo de PUT /social/stories/{storyId}/reaction. El catálogo se valida en el caso de uso. */
public record StoryReactionRequestDto(
        @NotBlank(message = "emoji es obligatorio")
        String emoji
) {
}
