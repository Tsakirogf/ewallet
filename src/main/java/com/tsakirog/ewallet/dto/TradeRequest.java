package com.tsakirog.ewallet.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;

import java.math.BigDecimal;

public record   TradeRequest(
        @NotNull @Positive BigDecimal amount
) {}
