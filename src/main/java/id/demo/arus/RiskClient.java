package id.demo.arus;

import java.net.http.HttpClient;
import java.time.Duration;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.*;
import org.springframework.web.server.ResponseStatusException;

@Component
class RiskClient {
    enum Decision { ALLOW, REVIEW, BLOCK }
    record Result(Decision decision) {}

    private final RestClient client;

    RiskClient(RestClient.Builder builder, @Value("${risk.url}") String url,
               @Value("${risk.password}") String password) {
        var http = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(Duration.ofSeconds(2)).build();
        var factory = new JdkClientHttpRequestFactory(http);
        factory.setReadTimeout(Duration.ofSeconds(4));
        client = builder.baseUrl(url).requestFactory(factory)
                .defaultHeaders(h -> h.setBasicAuth("arus", password)).build();
    }

    Decision check(UUID id, Payment payment) {
        try {
            Result result = client.post().uri("/api/checks/{id}", id)
                    .body(payment).retrieve().body(Result.class);
            if (result != null && result.decision() != null) return result.decision();
        } catch (HttpClientErrorException.Conflict e) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "ID risiko sudah dipakai");
        } catch (RestClientException e) {
            throw unavailable();
        }
        throw unavailable();
    }

    private ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                "Pemeriksaan risiko belum tersedia. Ulangi dengan ID dan data yang sama.");
    }
}
