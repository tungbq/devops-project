package shop;

import java.util.Map;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClient;

/** Takes an order: asks the stock service, then the payment provider. */
@SpringBootApplication
@RestController
public class Shop {
    private static final Logger log = LoggerFactory.getLogger(Shop.class);

    record Order(String product, String email) {}

    private final RestClient stock;
    private final RestClient payments;

    Shop(RestClient.Builder http, @Value("${stock.url}") String stockUrl, @Value("${payments.url}") String paymentsUrl) {
        stock = http.clone().baseUrl(stockUrl).build();
        payments = http.clone().baseUrl(paymentsUrl).build();
    }

    @PostMapping("/orders")
    @ResponseStatus(HttpStatus.CREATED)
    Map<String, String> order(@RequestBody Order order) {
        var number = UUID.randomUUID().toString();
        stock.post().uri("/stock/{product}/take", order.product()).retrieve().toBodilessEntity();
        payments.post().uri("/payments").body(Map.of("order", number)).retrieve().toBodilessEntity();
        // The number is enough to find the order. Logs are no place for the email address
        log.info("Order {} accepted", number);
        return Map.of("order", number);
    }

    public static void main(String[] args) {
        SpringApplication.run(Shop.class, args);
    }
}
