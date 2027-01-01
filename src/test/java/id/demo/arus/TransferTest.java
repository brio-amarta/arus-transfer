package id.demo.arus;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import java.time.Instant;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class TransferTest {
    private final Ledger ledger = mock(Ledger.class);
    private final RiskClient risk = mock(RiskClient.class);
    private final TransferApi api = new TransferApi(ledger, risk);
    private final UUID key = UUID.randomUUID();

    private Transfer givenTransfer(Transfer.Status status) {
        var transfer = new Transfer(key, "100001", "100002", 100, status, Instant.now());
        when(ledger.register(key, transfer.payment())).thenReturn(transfer);
        return transfer;
    }

    @ParameterizedTest
    @EnumSource(value = Transfer.Status.class, names = {"POSTED","BLOCKED","INSUFFICIENT"})
    void terminalReplaySkipsRemoteCall(Transfer.Status status) {
        var t = givenTransfer(status);
        assertEquals(t, api.transfer(key, t.payment()));
        verifyNoInteractions(risk);
    }

    @Test
    void reviewCanResume() {
        var t = givenTransfer(Transfer.Status.REVIEW);
        when(risk.check(key, t.payment())).thenReturn(RiskClient.Decision.ALLOW);
        api.transfer(key, t.payment());
        verify(ledger).settle(key, RiskClient.Decision.ALLOW);
    }
}
