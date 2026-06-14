package com.tsakirog.ewallet.controller;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.tsakirog.ewallet.TestcontainersConfiguration;
import com.tsakirog.ewallet.dto.DepositRequest;
import com.tsakirog.ewallet.dto.TradeRequest;
import com.tsakirog.ewallet.model.OperationType;
import com.tsakirog.ewallet.repository.TransactionRepository;
import com.tsakirog.ewallet.repository.WalletRepository;
import org.hamcrest.Matchers;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.RequestPostProcessor;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.context.WebApplicationContext;

import java.math.BigDecimal;

import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.httpBasic;
import static org.springframework.security.test.web.servlet.setup.SecurityMockMvcConfigurers.springSecurity;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@Import(TestcontainersConfiguration.class)
class WalletControllerE2ETest {

    @Autowired WebApplicationContext wac;
    @Autowired WalletRepository walletRepository;
    @Autowired TransactionRepository transactionRepository;

    private final ObjectMapper objectMapper = new ObjectMapper();

    MockMvc mockMvc;

    static final String USER_ID = "e2e-user";
    static final BigDecimal AMOUNT = new BigDecimal("100.00");

    @BeforeEach
    void setUp() {
        mockMvc = MockMvcBuilders.webAppContextSetup(wac).apply(springSecurity()).build();
        transactionRepository.deleteAll();
        walletRepository.deleteAll();
    }

    // ── createWallet ──────────────────────────────────────────────────────────

    @Test
    void createWallet_returns201WithBody() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.userId").value(USER_ID))
                .andExpect(jsonPath("$.balance").value(0));
    }

    @Test
    void createWallet_duplicate_returns409() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));

        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.status").value(409));
    }

    // ── getWallet ─────────────────────────────────────────────────────────────

    @Test
    void getWallet_returns200() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));

        mockMvc.perform(get("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.userId").value(USER_ID))
                .andExpect(jsonPath("$.balance").value(0));
    }

    @Test
    void getWallet_notFound_returns404() throws Exception {
        mockMvc.perform(get("/wallets/unknown-user").with(auth()))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.status").value(404));
    }

    // ── deposit ───────────────────────────────────────────────────────────────

    @Test
    void deposit_returns200WithTransactionResponse() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));

        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(AMOUNT))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.type").value(OperationType.DEPOSIT.name()))
                .andExpect(jsonPath("$.amount").value(100.00))
                .andExpect(jsonPath("$.balanceAfter").value(100.00))
                .andExpect(jsonPath("$.userId").value(USER_ID))
                .andExpect(jsonPath("$.idempotencyKey").value("dep-1"));
    }

    @Test
    void deposit_missingIdempotencyKeyHeader_returns400() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));

        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(AMOUNT))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value(Matchers.containsString("Idempotency-Key")));
    }

    @Test
    void deposit_invalidAmount_returns400() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));

        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-bad")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(new BigDecimal("-50")))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error").value("Bad Request"));
    }

    @Test
    void deposit_walletNotFound_returns404() throws Exception {
        mockMvc.perform(post("/wallets/ghost/deposit")
                        .with(auth())
                        .header("Idempotency-Key", "dep-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(AMOUNT))))
                .andExpect(status().isNotFound());
    }

    @Test
    void deposit_idempotencyReplay_returns200_balanceCreditedOnce() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                .with(auth())
                .header("Idempotency-Key", "dep-idem")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json(new DepositRequest(AMOUNT))));

        // Replay
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-idem")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(AMOUNT))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.balanceAfter").value(100.00));

        // Balance credited only once
        mockMvc.perform(get("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(jsonPath("$.balance").value(100.00));
    }

    @Test
    void deposit_idempotencyConflict_returns409() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                .with(auth())
                .header("Idempotency-Key", "dep-conflict")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json(new DepositRequest(new BigDecimal("100.00")))));

        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-conflict")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(new BigDecimal("200.00")))))
                .andExpect(status().isConflict());
    }

    // ── trade ─────────────────────────────────────────────────────────────────

    @Test
    void trade_returns200WithTransactionResponse() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                .with(auth())
                .header("Idempotency-Key", "dep-1")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json(new DepositRequest(new BigDecimal("200.00")))));

        mockMvc.perform(post("/wallets/{userId}/trade", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "trade-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new TradeRequest(AMOUNT))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.type").value(OperationType.TRADE.name()))
                .andExpect(jsonPath("$.amount").value(100.00))
                .andExpect(jsonPath("$.balanceAfter").value(100.00));
    }

    @Test
    void trade_insufficientFunds_returns422() throws Exception {
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()));
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                .with(auth())
                .header("Idempotency-Key", "dep-1")
                .contentType(MediaType.APPLICATION_JSON)
                .content(json(new DepositRequest(new BigDecimal("50.00")))));

        mockMvc.perform(post("/wallets/{userId}/trade", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "trade-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new TradeRequest(AMOUNT))))
                .andExpect(status().isUnprocessableEntity())
                .andExpect(jsonPath("$.status").value(422));
    }

    @Test
    void trade_walletNotFound_returns404() throws Exception {
        mockMvc.perform(post("/wallets/ghost/trade")
                        .with(auth())
                        .header("Idempotency-Key", "trade-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new TradeRequest(AMOUNT))))
                .andExpect(status().isNotFound());
    }

    // ── security ──────────────────────────────────────────────────────────────

    @Test
    void unauthenticatedRequest_returns401() throws Exception {
        mockMvc.perform(get("/wallets/{userId}", USER_ID))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void wrongCredentials_returns401() throws Exception {
        mockMvc.perform(get("/wallets/{userId}", USER_ID)
                        .with(httpBasic("testuser", "wrongpassword")))
                .andExpect(status().isUnauthorized());
    }

    // ── full flow ─────────────────────────────────────────────────────────────

    @Test
    void fullFlow_createDepositTrade_balanceConsistent() throws Exception {
        // Create
        mockMvc.perform(post("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(status().isCreated());

        // Deposit 200
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(new BigDecimal("200.00")))))
                .andExpect(jsonPath("$.balanceAfter").value(200.00));

        // Deposit 50
        mockMvc.perform(post("/wallets/{userId}/deposit", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "dep-2")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new DepositRequest(new BigDecimal("50.00")))))
                .andExpect(jsonPath("$.balanceAfter").value(250.00));

        // Trade 80
        mockMvc.perform(post("/wallets/{userId}/trade", USER_ID)
                        .with(auth())
                        .header("Idempotency-Key", "trade-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json(new TradeRequest(new BigDecimal("80.00")))))
                .andExpect(jsonPath("$.balanceAfter").value(170.00));

        // Final balance: 200 + 50 - 80 = 170
        mockMvc.perform(get("/wallets/{userId}", USER_ID).with(auth()))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.balance").value(170.00));
    }

    // ── helpers ───────────────────────────────────────────────────────────────

    private RequestPostProcessor auth() {
        return httpBasic("testuser", "testpass");
    }

    private String json(Object obj) throws Exception {
        return objectMapper.writeValueAsString(obj);
    }
}
