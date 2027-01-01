package id.demo.arus;

import java.time.Instant;
import java.util.UUID;

record Transfer(UUID id, String fromAccount, String toAccount, long amount, Status status, Instant createdAt) {
    enum Status { PENDING, REVIEW, BLOCKED, INSUFFICIENT, POSTED }

    boolean finished() {
        return status != Status.PENDING && status != Status.REVIEW;
    }

    Payment payment() {
        return new Payment(fromAccount, toAccount, amount);
    }
}
