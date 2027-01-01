package id.demo.arus;

import java.util.*;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import static id.demo.arus.Transfer.Status.*;

@Service
class Ledger {
    record Account(String number, String holder, long balance) {}
    record Entry(String account, long delta) {}

    private static final RowMapper<Transfer> MAPPER = (rs, n) -> new Transfer(
            rs.getObject("id", UUID.class), rs.getString("sender"), rs.getString("recipient"),
            rs.getLong("amount"), Transfer.Status.valueOf(rs.getString("status")),
            rs.getTimestamp("created_at").toInstant());

    private final JdbcClient db;

    Ledger(JdbcClient db) {
        this.db = db;
    }

    List<Account> accounts() {
        return db.sql("select * from accounts order by number").query(Account.class).list();
    }

    List<Transfer> recent() {
        return db.sql("select * from transfers order by created_at desc limit 50").query(MAPPER).list();
    }

    List<Entry> entries(UUID id) {
        find(id, false);
        return db.sql("select account, delta from entries where transfer_id=? order by delta")
                .param(id).query(Entry.class).list();
    }

    Transfer find(UUID id, boolean lock) {
        return db.sql("select * from transfers where id=?" + (lock ? " for update" : ""))
                .param(id).query(MAPPER).optional()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Transfer tidak ditemukan"));
    }

    // Commit the key before calling risk so that a timeout cannot free it for another payload.
    @Transactional
    public Transfer register(UUID id, Payment p) {
        int count = db.sql("select count(*) from accounts where number in (?,?)")
                .params(p.fromAccount(), p.toAccount()).query(Integer.class).single();
        if (count != 2) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Rekening tidak ditemukan");
        db.sql("""
                insert into transfers(id, sender, recipient, amount, status)
                values (?, ?, ?, ?, 'PENDING') on conflict (id) do nothing
                """).params(id, p.fromAccount(), p.toAccount(), p.amount()).update();
        Transfer existing = find(id, false);
        if (!existing.payment().equals(p)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "ID sudah dipakai untuk transfer lain");
        }
        return existing;
    }

    @Transactional
    public Transfer settle(UUID id, RiskClient.Decision decision) {
        Transfer current = find(id, true);
        if (current.finished()) return current;
        Transfer.Status status = switch (decision) {
            case BLOCK -> BLOCKED;
            case REVIEW -> REVIEW;
            case ALLOW -> post(id, current.payment());
        };
        db.sql("update transfers set status=? where id=?").params(status.name(), id).update();
        return find(id, false);
    }

    private Transfer.Status post(UUID id, Payment p) {
        // The same lock order for A -> B and B -> A prevents a circular wait.
        var locked = db.sql("select * from accounts where number in (?,?) order by number for update")
                .params(p.fromAccount(), p.toAccount()).query(Account.class).list();
        Account sender = locked.stream().filter(a -> a.number().equals(p.fromAccount())).findFirst().orElseThrow();
        if (sender.balance() < p.amount()) return INSUFFICIENT;
        book(id, p.fromAccount(), -p.amount());
        book(id, p.toAccount(), p.amount());
        return POSTED;
    }

    private void book(UUID id, String account, long delta) {
        db.sql("update accounts set balance=balance+? where number=?").params(delta, account).update();
        db.sql("insert into entries(transfer_id, account, delta) values (?,?,?)")
                .params(id, account, delta).update();
    }
}
