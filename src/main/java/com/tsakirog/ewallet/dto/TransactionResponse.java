package com.tsakirog.ewallet.dto;

import com.tsakirog.ewallet.model.OperationType;
import com.tsakirog.ewallet.model.Transaction;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

public record TransactionResponse(
        UUID id,
        String userId,
        OperationType type,
        BigDecimal amount,
        BigDecimal balanceAfter,
        String idempotencyKey,
        Instant createdAt
) {
    public static TransactionResponse from(Transaction t) {
        return new TransactionResponse(
                t.getId(),
                t.getUserId(),
                t.getType(),
                t.getAmount(),
                t.getBalanceAfter(),
                t.getIdempotencyKey(),
                t.getCreatedAt()
        );
    }
}
