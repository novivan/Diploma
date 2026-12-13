package ru.novivan.diploma;

import com.jayway.jsonpath.JsonPath;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.ActiveProfiles;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "spring.datasource.url=${TEST_DB_URL}",
        "diploma.demo.learner-id=9001"
})
@ActiveProfiles("demo")
@EnabledIfEnvironmentVariable(named = "TEST_DB_URL", matches = ".+")
class LearningFeedIntegrationTest {
    @LocalServerPort
    private int port;

    @Autowired
    private JdbcClient jdbc;

    private final HttpClient http = HttpClient.newHttpClient();

    @BeforeEach
    void prepareLearner() {
        jdbc.sql("DELETE FROM learning.video_progress WHERE learner_id = 9001").update();
        jdbc.sql("INSERT INTO learning.enrollments VALUES (9001, 1) ON CONFLICT DO NOTHING").update();
    }

    @Test
    void unlocksNextVideoAtNinetyPercentAndKeepsProgressOnRetry() throws Exception {
        assertThat(feedIds()).containsExactly(101);
        assertThat(watch(102, "60").statusCode()).isEqualTo(404);
        assertThat(watch(101, "null").statusCode()).isEqualTo(400);
        assertThat(watch(101, "61").statusCode()).isEqualTo(400);
        assertThat(watch(101, "53").statusCode()).isEqualTo(200);
        assertThat(feedIds()).containsExactly(101);

        var completed = watch(101, "54");
        assertThat(completed.statusCode()).isEqualTo(200);
        assertThat(JsonPath.<Boolean>read(completed.body(), "$.completed")).isTrue();
        assertThat(feedIds()).containsExactly(101, 102);

        assertThat(watch(101, "54").statusCode()).isEqualTo(200);
        var delayed = watch(101, "20");
        assertThat(delayed.statusCode()).isEqualTo(200);
        assertThat(JsonPath.<Integer>read(delayed.body(), "$.watchedSeconds")).isEqualTo(54);
        assertThat(jdbc.sql("SELECT count(*) FROM learning.video_progress WHERE learner_id = 9001")
                .query(Integer.class).single()).isEqualTo(1);
    }

    private List<Integer> feedIds() throws Exception {
        var result = http.send(HttpRequest.newBuilder(uri("/feed")).build(), HttpResponse.BodyHandlers.ofString());
        assertThat(result.statusCode()).isEqualTo(200);
        return JsonPath.read(result.body(), "$[*].id");
    }

    private HttpResponse<String> watch(int videoId, String seconds) throws Exception {
        var request = HttpRequest.newBuilder(uri("/videos/" + videoId + "/watch"))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString("{\"watchedSeconds\":" + seconds + "}"))
                .build();
        return http.send(request, HttpResponse.BodyHandlers.ofString());
    }

    private URI uri(String path) {
        return URI.create("http://127.0.0.1:" + port + "/api/demo" + path);
    }
}
