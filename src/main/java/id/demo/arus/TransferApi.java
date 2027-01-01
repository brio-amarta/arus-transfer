package id.demo.arus;

import jakarta.validation.Valid;
import java.util.*;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api")
class TransferApi {
    private final Ledger ledger;
    private final RiskClient risk;

    TransferApi(Ledger ledger, RiskClient risk) {
        this.ledger = ledger;
        this.risk = risk;
    }

    @PostMapping(value = "/transfers", consumes = "application/json")
    Transfer transfer(@RequestHeader("Idempotency-Key") UUID key, @Valid @RequestBody Payment payment) {
        Transfer t = ledger.register(key, payment);
        if (t.finished()) return t;
        // Never keep a database transaction open while waiting for HTTP.
        return ledger.settle(key, risk.check(key, payment));
    }

    @GetMapping("/accounts")
    List<Ledger.Account> accounts() { return ledger.accounts(); }

    @GetMapping("/transfers")
    List<Transfer> transfers() { return ledger.recent(); }

    @GetMapping("/transfers/{id}")
    Transfer transfer(@PathVariable UUID id) { return ledger.find(id, false); }

    @GetMapping("/transfers/{id}/entries")
    List<Ledger.Entry> entries(@PathVariable UUID id) { return ledger.entries(id); }
}
