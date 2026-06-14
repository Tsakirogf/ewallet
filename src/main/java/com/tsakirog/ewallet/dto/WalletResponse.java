package com.tsakirog.ewallet.dto;

import com.tsakirog.ewallet.model.Wallet;

import java.math.BigDecimal;
import java.time.Instant;

public record WalletResponse(
        String userId,
        BigDecimal balance,
        Instant createdAt,
        Instant updatedAt
) {
    public static WalletResponse from(Wallet w) {
        return new WalletResponse(
                w.getUserId(),
                w.getBalance(),
                w.getCreatedAt(),
                w.getUpdatedAt()
        );
    }
}
