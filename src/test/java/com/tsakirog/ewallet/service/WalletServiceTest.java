package com.tsakirog.ewallet.service;

import com.tsakirog.ewallet.dto.DepositRequest;
import com.tsakirog.ewallet.dto.TradeRequest;
import com.tsakirog.ewallet.dto.TransactionResponse;
import com.tsakirog.ewallet.dto.WalletResponse;
import com.tsakirog.ewallet.exception.IdempotencyConflictException;
import com.tsakirog.ewallet.exception.InsufficientFundsException;
import com.tsakirog.ewallet.exception.WalletAlreadyExistsException;
import com.tsakirog.ewallet.exception.WalletNotFoundException;
import com.tsakirog.ewallet.model.OperationType;
import com.tsakirog.ewallet.model.Transaction;
import com.tsakirog.ewallet.model.Wallet;
import com.tsakirog.ewallet.repository.TransactionRepository;
import com.tsakirog.ewallet.repository.WalletRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class WalletServiceTest {

    @Mock WalletRepository walletRepository;
    @Mock TransactionRepository transactionRepository;
    @InjectMocks WalletService walletService;

    static final String USER_ID = "user-abc";
    static final String KEY = "idem-001";
    static final BigDecimal AMOUNT = new BigDecimal("100.00");
    static final BigDecimal BALANCE = new BigDecimal("500.00");

    Wallet wallet;

    @BeforeEach
    void setUp() {
        wallet = new Wallet(USER_ID);
        wallet.setBalance(BALANCE);
    }

    // ── createWallet ──────────────────────────────────────────────────────────

    @Test
    void createWallet_succeeds() {
        when(walletRepository.existsById(USER_ID)).thenReturn(false);
        when(walletRepository.save(any(Wallet.class))).thenAnswer(i -> i.getArgument(0));

        WalletResponse response = walletService.createWallet(USER_ID);

        assertThat(response.userId()).isEqualTo(USER_ID);
        assertThat(response.balance()).isEqualByComparingTo(BigDecimal.ZERO);
    }

    @Test
    void createWallet_throwsWhenAlreadyExists() {
        when(walletRepository.existsById(USER_ID)).thenReturn(true);

        assertThatThrownBy(() -> walletService.createWallet(USER_ID))
                .isInstanceOf(WalletAlreadyExistsException.class);

        verify(walletRepository, never()).save(any());
    }

    // ── getWallet ─────────────────────────────────────────────────────────────

    @Test
    void getWallet_returnsWallet() {
        when(walletRepository.findById(USER_ID)).thenReturn(Optional.of(wallet));

        WalletResponse response = walletService.getWallet(USER_ID);

        assertThat(response.userId()).isEqualTo(USER_ID);
        assertThat(response.balance()).isEqualByComparingTo(BALANCE);
    }

    @Test
    void getWallet_throwsWhenNotFound() {
        when(walletRepository.findById(USER_ID)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> walletService.getWallet(USER_ID))
                .isInstanceOf(WalletNotFoundException.class);
    }

    // ── deposit ───────────────────────────────────────────────────────────────

    @Test
    void deposit_creditsBalance() {
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));
        when(walletRepository.save(any())).thenAnswer(i -> i.getArgument(0));
        when(transactionRepository.save(any())).thenAnswer(i -> i.getArgument(0));

        walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY);

        ArgumentCaptor<Wallet> captor = ArgumentCaptor.forClass(Wallet.class);
        verify(walletRepository).save(captor.capture());
        assertThat(captor.getValue().getBalance()).isEqualByComparingTo(BALANCE.add(AMOUNT));
    }

    @Test
    void deposit_responseHasCorrectFields() {
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));
        when(walletRepository.save(any())).thenAnswer(i -> i.getArgument(0));
        when(transactionRepository.save(any())).thenAnswer(i -> i.getArgument(0));

        TransactionResponse response = walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY);

        assertThat(response.type()).isEqualTo(OperationType.DEPOSIT);
        assertThat(response.amount()).isEqualByComparingTo(AMOUNT);
        assertThat(response.balanceAfter()).isEqualByComparingTo(BALANCE.add(AMOUNT));
        assertThat(response.userId()).isEqualTo(USER_ID);
        assertThat(response.idempotencyKey()).isEqualTo(KEY);
    }

    @Test
    void deposit_replay_returnsSameResultWithoutReExecuting() {
        String hash = computeHash(USER_ID, OperationType.DEPOSIT, AMOUNT);
        Transaction existing = buildTx(USER_ID, OperationType.DEPOSIT, AMOUNT, BALANCE.add(AMOUNT), KEY, hash);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        TransactionResponse response = walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY);

        assertThat(response.idempotencyKey()).isEqualTo(KEY);
        assertThat(response.balanceAfter()).isEqualByComparingTo(BALANCE.add(AMOUNT));
        verify(walletRepository, never()).findByIdForUpdate(any());
        verify(transactionRepository, never()).save(any());
    }

    @Test
    void deposit_conflict_throwsIdempotencyConflictException() {
        // Same key, but the stored hash won't match the computed one for this request
        Transaction existing = buildTx(USER_ID, OperationType.DEPOSIT, AMOUNT, BALANCE.add(AMOUNT), KEY, "stale-hash");
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        assertThatThrownBy(() -> walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY))
                .isInstanceOf(IdempotencyConflictException.class);

        verify(walletRepository, never()).findByIdForUpdate(any());
    }

    @Test
    void deposit_walletNotFound_throws() {
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY))
                .isInstanceOf(WalletNotFoundException.class);
    }

    // ── trade ─────────────────────────────────────────────────────────────────

    @Test
    void trade_debitsBalance() {
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));
        when(walletRepository.save(any())).thenAnswer(i -> i.getArgument(0));
        when(transactionRepository.save(any())).thenAnswer(i -> i.getArgument(0));

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY);

        ArgumentCaptor<Wallet> captor = ArgumentCaptor.forClass(Wallet.class);
        verify(walletRepository).save(captor.capture());
        assertThat(captor.getValue().getBalance()).isEqualByComparingTo(BALANCE.subtract(AMOUNT));
    }

    @Test
    void trade_exactBalance_succeeds() {
        // boundary: trade amount equals balance exactly — must succeed, leaving zero
        wallet.setBalance(AMOUNT);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));
        when(walletRepository.save(any())).thenAnswer(i -> i.getArgument(0));
        when(transactionRepository.save(any())).thenAnswer(i -> i.getArgument(0));

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY);

        ArgumentCaptor<Wallet> captor = ArgumentCaptor.forClass(Wallet.class);
        verify(walletRepository).save(captor.capture());
        assertThat(captor.getValue().getBalance()).isEqualByComparingTo(BigDecimal.ZERO);
    }

    @Test
    void trade_oneSmallestUnitOverBalance_throwsInsufficientFunds() {
        // boundary: one DECIMAL(19,4) unit above balance must be rejected
        BigDecimal overBalance = BALANCE.add(new BigDecimal("0.0001"));
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(overBalance), KEY))
                .isInstanceOf(InsufficientFundsException.class);

        verify(walletRepository, never()).save(any());
        verify(transactionRepository, never()).save(any());
    }

    @Test
    void trade_insufficientFunds_doesNotPersistAnything() {
        BigDecimal tooMuch = BALANCE.multiply(new BigDecimal("2"));
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(tooMuch), KEY))
                .isInstanceOf(InsufficientFundsException.class);

        verify(walletRepository, never()).save(any());
        verify(transactionRepository, never()).save(any());
    }

    @Test
    void trade_replay_returnsSameResultWithoutReExecuting() {
        String hash = computeHash(USER_ID, OperationType.TRADE, AMOUNT);
        Transaction existing = buildTx(USER_ID, OperationType.TRADE, AMOUNT, BALANCE.subtract(AMOUNT), KEY, hash);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        TransactionResponse response = walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY);

        assertThat(response.idempotencyKey()).isEqualTo(KEY);
        assertThat(response.balanceAfter()).isEqualByComparingTo(BALANCE.subtract(AMOUNT));
        verify(walletRepository, never()).findByIdForUpdate(any());
        verify(transactionRepository, never()).save(any());
    }

    @Test
    void trade_conflict_throwsIdempotencyConflictException() {
        Transaction existing = buildTx(USER_ID, OperationType.TRADE, AMOUNT, BALANCE.subtract(AMOUNT), KEY, "stale-hash");
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY))
                .isInstanceOf(IdempotencyConflictException.class);

        verify(walletRepository, never()).findByIdForUpdate(any());
    }

    @Test
    void trade_walletNotFound_throws() {
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY))
                .isInstanceOf(WalletNotFoundException.class);
    }

    // ── hash sensitivity ─────────────────────────────────────────────────────

    @Test
    void deposit_crossUserSameKey_treatedAsConflict() {
        // Hash includes userId — user-B cannot accidentally replay user-A's key
        String otherUserId = "user-xyz";
        String hashForOtherUser = computeHash(otherUserId, OperationType.DEPOSIT, AMOUNT);
        Transaction existing = buildTx(otherUserId, OperationType.DEPOSIT, AMOUNT, AMOUNT, KEY, hashForOtherUser);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        // USER_ID's hash differs from otherUserId's hash → conflict
        assertThatThrownBy(() -> walletService.deposit(USER_ID, new DepositRequest(AMOUNT), KEY))
                .isInstanceOf(IdempotencyConflictException.class);
    }

    @Test
    void trade_keyOriginallyUsedForDeposit_treatedAsConflict() {
        // Hash includes operation type — a deposit key cannot be silently replayed as a trade
        String depositHash = computeHash(USER_ID, OperationType.DEPOSIT, AMOUNT);
        Transaction existing = buildTx(USER_ID, OperationType.DEPOSIT, AMOUNT, BALANCE.add(AMOUNT), KEY, depositHash);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        // trade computes hash(USER_ID, TRADE, AMOUNT) which differs from depositHash
        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(AMOUNT), KEY))
                .isInstanceOf(IdempotencyConflictException.class);
    }

    @Test
    void deposit_bigDecimalScaleDifference_treatedAsConflict() {
        // toPlainString() is scale-sensitive: "100" ≠ "100.00" → different hash
        // Clients must send the exact same numeric representation on retry
        BigDecimal withScale = new BigDecimal("100.00");
        BigDecimal withoutScale = new BigDecimal("100");

        String hashWithScale = computeHash(USER_ID, OperationType.DEPOSIT, withScale);
        Transaction existing = buildTx(USER_ID, OperationType.DEPOSIT, withScale, BALANCE.add(withScale), KEY, hashWithScale);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.of(existing));

        // replay with "100" (no scale) produces a different hash
        assertThatThrownBy(() -> walletService.deposit(USER_ID, new DepositRequest(withoutScale), KEY))
                .isInstanceOf(IdempotencyConflictException.class);
    }

    @Test
    void trade_zeroBalance_throwsInsufficientFunds() {
        wallet.setBalance(BigDecimal.ZERO);
        when(transactionRepository.findByIdempotencyKey(KEY)).thenReturn(Optional.empty());
        when(walletRepository.findByIdForUpdate(USER_ID)).thenReturn(Optional.of(wallet));

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(new BigDecimal("0.0001")), KEY))
                .isInstanceOf(InsufficientFundsException.class);

        verify(walletRepository, never()).save(any());
        verify(transactionRepository, never()).save(any());
    }

    // ── helpers ───────────────────────────────────────────────────────────────

    private static Transaction buildTx(String userId, OperationType type, BigDecimal amount,
                                       BigDecimal balanceAfter, String idempotencyKey, String requestHash) {
        Transaction tx = new Transaction();
        tx.setUserId(userId);
        tx.setType(type);
        tx.setAmount(amount);
        tx.setBalanceAfter(balanceAfter);
        tx.setIdempotencyKey(idempotencyKey);
        tx.setRequestHash(requestHash);
        return tx;
    }

    static String computeHash(String userId, OperationType type, BigDecimal amount) {
        try {
            String input = userId + ":" + type.name() + ":" + amount.toPlainString();
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(input.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest);
        } catch (NoSuchAlgorithmException e) {
            throw new RuntimeException(e);
        }
    }
}
