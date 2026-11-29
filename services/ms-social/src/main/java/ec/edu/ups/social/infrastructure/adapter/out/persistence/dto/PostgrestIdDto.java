package ec.edu.ups.social.infrastructure.adapter.out.persistence.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import java.util.UUID;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PostgrestIdDto(UUID id) {
}
