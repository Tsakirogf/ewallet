package com.tsakirog.ewallet.service;

import com.tsakirog.ewallet.TestcontainersConfiguration;
import com.tsakirog.ewallet.dto.DepositRequest;
import com.tsakirog.ewallet.dto.TradeRequest;
import com.tsakirog.ewallet.dto.TransactionResponse;
import com.tsakirog.ewallet.exception.IdempotencyConflictException;
import com.tsakirog.ewallet.exception.InsufficientFundsException;
import com.tsakirog.ewallet.exception.WalletAlreadyExistsException;
import com.tsakirog.ewallet.model.OperationType;
import com.tsakirog.ewallet.repository.TransactionRepository;
import com.tsakirog.ewallet.repository.WalletRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;

import java.math.BigDecimal;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

@SpringBootTest
@Import(TestcontainersConfiguration.class)
class WalletServiceComponentTest {

    @Autowired WalletService walletService;
    @Autowired WalletRepository walletRepository;
    @Autowired TransactionRepository transactionRepository;

    static final String USER_ID = "component-user";
    static final BigDecimal AMOUNT = new BigDecimal("100.00");

    @BeforeEach
    void cleanUp() {
        // FK constraint: transactions must be deleted before wallets
        transactionRepository.deleteAll();
        walletRepository.deleteAll();
    }

    // ── createWallet ──────────────────────────────────────────────────────────

    @Test
    void createWallet_persistsWithZeroBalance() {
        var response = walletService.createWallet(USER_ID);

        assertThat(response.userId()).isEqualTo(USER_ID);
        assertThat(response.balance()).isEqualByComparingTo(BigDecimal.ZERO);
        assertThat(walletRepository.findById(USER_ID)).isPresent();
    }

    @Test
    void createWallet_duplicate_throws() {
        walletService.createWallet(USER_ID);

        assertThatThrownBy(() -> walletService.createWallet(USER_ID))
                .isInstanceOf(WalletAlreadyExistsException.class);

        assertThat(walletRepository.count()).isEqualTo(1);
    }

    // ── deposit ───────────────────────────────────────────────────────────────

    @Test
    void deposit_balanceReflectedInWallet() {
        walletService.createWallet(USER_ID);

        walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(AMOUNT);
    }

    @Test
    void deposit_createsTransactionRecord() {
        walletService.createWallet(USER_ID);

        TransactionResponse tx = walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        assertThat(transactionRepository.findByUserIdAndTypeAndIdempotencyKey(USER_ID, OperationType.DEPOSIT, "dep-1")).isPresent();
        assertThat(tx.balanceAfter()).isEqualByComparingTo(AMOUNT);
        assertThat(tx.amount()).isEqualByComparingTo(AMOUNT);
    }

    @Test
    void multipleDeposits_balanceAccumulates() {
        walletService.createWallet(USER_ID);

        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("100.00")), "dep-1");
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("200.00")), "dep-2");
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("50.50")), "dep-3");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("350.50"));
    }

    // ── trade ─────────────────────────────────────────────────────────────────

    @Test
    void trade_balanceReflected() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("300.00")), "dep-1");

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("200.00"));
    }

    @Test
    void trade_insufficientFunds_throws() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("50.00")), "dep-1");

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1"))
                .isInstanceOf(InsufficientFundsException.class);
    }

    @Test
    void trade_insufficientFunds_balanceUnchanged() {
        // failed trade must roll back — balance must be unchanged
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("50.00")), "dep-1");

        assertThatThrownBy(() -> walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1"))
                .isInstanceOf(InsufficientFundsException.class);

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("50.00"));
    }

    @Test
    void trade_drainToExactZero_succeeds() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(BigDecimal.ZERO);
    }

    // ── idempotency ───────────────────────────────────────────────────────────

    @Test
    void deposit_idempotencyReplay_doesNotDoubleCredit() {
        walletService.createWallet(USER_ID);
        TransactionResponse first = walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        TransactionResponse replay = walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        // balance must not have doubled
        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(AMOUNT);
        // replay returns the original stored result
        assertThat(replay.balanceAfter()).isEqualByComparingTo(first.balanceAfter());
        assertThat(transactionRepository.count()).isEqualTo(1);
    }

    @Test
    void deposit_idempotencyConflict_sameKeyDifferentAmount_throws() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("100.00")), "dep-1");

        assertThatThrownBy(() ->
                walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("200.00")), "dep-1"))
                .isInstanceOf(IdempotencyConflictException.class);

        // no second transaction must have been written
        assertThat(transactionRepository.count()).isEqualTo(1);
    }

    @Test
    void trade_idempotencyReplay_doesNotDoubleDebit() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("300.00")), "dep-1");
        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1");

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("200.00"));
        assertThat(transactionRepository.count()).isEqualTo(2); // dep + one trade
    }

    // ── cross-cutting corner cases ────────────────────────────────────────────

    @Test
    void crossUser_sameIdempotencyKey_isIndependent() {
        // Idempotency is scoped per (userId, type, key) — the same key used by two different
        // users is entirely independent: both operations succeed and each wallet is credited once.
        String userA = "user-a";
        String userB = "user-b";
        walletService.createWallet(userA);
        walletService.createWallet(userB);

        walletService.deposit(userA, new DepositRequest(AMOUNT), "shared-key");
        walletService.deposit(userB, new DepositRequest(AMOUNT), "shared-key");

        assertThat(walletService.getWallet(userA).balance()).isEqualByComparingTo(AMOUNT);
        assertThat(walletService.getWallet(userB).balance()).isEqualByComparingTo(AMOUNT);
        assertThat(transactionRepository.count()).isEqualTo(2);
    }

    @Test
    void trade_zeroBalanceWallet_throws() {
        walletService.createWallet(USER_ID);

        assertThatThrownBy(() ->
                walletService.trade(USER_ID, new TradeRequest(new BigDecimal("0.0001")), "trade-1"))
                .isInstanceOf(InsufficientFundsException.class);
    }

    @Test
    void deposit_minimumPrecisionAmount_persistedCorrectly() {
        walletService.createWallet(USER_ID);

        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("0.0001")), "dep-1");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("0.0001"));
    }

    @Test
    void sequentialTrades_exhaustBalance_finalTradeFailsWithInsufficientFunds() {
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("300.00")), "dep-1");

        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-1");
        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-2");
        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-3");

        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(BigDecimal.ZERO);

        assertThatThrownBy(() ->
                walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-4"))
                .isInstanceOf(InsufficientFundsException.class);
    }

    @Test
    void failedTrade_doesNotConsumeIdempotencyKey_canSucceedAfterTopUp() {
        // A trade that fails due to insufficient funds must not write a transaction row,
        // so the same idempotency key can be retried once the wallet is funded
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("50.00")), "dep-1");

        assertThatThrownBy(() ->
                walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-retry"))
                .isInstanceOf(InsufficientFundsException.class);

        // fund the wallet, then retry with the same key
        walletService.deposit(USER_ID, new DepositRequest(new BigDecimal("100.00")), "dep-2");
        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "trade-retry");

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(new BigDecimal("50.00"));
        assertThat(transactionRepository.count()).isEqualTo(3); // dep-1, dep-2, trade-retry
    }

    @Test
    void deposit_keyReusedForTradeOperation_treatedAsIndependentOperation() {
        // Idempotency is scoped per (userId, type, key) — the same key used for DEPOSIT
        // and then TRADE are independent operations. Both succeed; the deposit credits and
        // the trade debits the same amount, leaving balance at zero.
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "op-1");
        walletService.trade(USER_ID, new TradeRequest(AMOUNT), "op-1");

        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(BigDecimal.ZERO);
        assertThat(transactionRepository.count()).isEqualTo(2);
    }

    // ── concurrency ───────────────────────────────────────────────────────────

    @Test
    void concurrentDeposits_allLand_pessimisticLockPreventsLostUpdates() throws InterruptedException {
        walletService.createWallet(USER_ID);

        int threads = 5;
        CountDownLatch ready = new CountDownLatch(threads);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done = new CountDownLatch(threads);
        List<Throwable> errors = new CopyOnWriteArrayList<>();

        ExecutorService executor = Executors.newFixedThreadPool(threads);
        for (int i = 0; i < threads; i++) {
            final String key = "concurrent-dep-" + i;
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.deposit(USER_ID, new DepositRequest(AMOUNT), key);
                } catch (Throwable t) {
                    errors.add(t);
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown(); // release all threads simultaneously
        assertThat(done.await(15, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        assertThat(errors).isEmpty();
        BigDecimal expected = AMOUNT.multiply(new BigDecimal(threads));
        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(expected);
        assertThat(transactionRepository.count()).isEqualTo(threads);
    }

    @Test
    void concurrentTrades_onlyOneSucceeds_whenBalanceCoversExactlyOne() throws InterruptedException {
        // Fund the wallet for exactly one trade; the other thread must fail with InsufficientFunds,
        // not silently corrupt the balance
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "dep-1");

        int threads = 2;
        CountDownLatch ready = new CountDownLatch(threads);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done = new CountDownLatch(threads);
        List<Throwable> errors = new CopyOnWriteArrayList<>();

        ExecutorService executor = Executors.newFixedThreadPool(threads);
        for (int i = 0; i < threads; i++) {
            final String key = "concurrent-trade-" + i;
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.trade(USER_ID, new TradeRequest(AMOUNT), key);
                } catch (InsufficientFundsException e) {
                    errors.add(e);
                } catch (Throwable t) {
                    errors.add(t);
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown();
        assertThat(done.await(15, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        // Exactly one InsufficientFundsException, no unexpected errors
        assertThat(errors).hasSize(1)
                .allSatisfy(e -> assertThat(e).isInstanceOf(InsufficientFundsException.class));
        // Balance must be exactly zero — not negative, not AMOUNT
        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(BigDecimal.ZERO);
        assertThat(transactionRepository.count()).isEqualTo(2); // dep + one trade
    }

    @Test
    void concurrentDeposits_sameIdempotencyKey_balanceCreditedExactlyOnce() throws InterruptedException {
        // Race: multiple threads slip past the idempotency lookup simultaneously (check-then-act gap).
        // The DB unique constraint on idempotency_key is the safety net — only one INSERT lands,
        // the rest roll back. The losing threads receive an exception (DataIntegrityViolationException
        // wrapped by Spring), but data integrity is preserved: balance credited exactly once.
        walletService.createWallet(USER_ID);

        int threads = 5;
        CountDownLatch ready = new CountDownLatch(threads);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done  = new CountDownLatch(threads);

        ExecutorService executor = Executors.newFixedThreadPool(threads);
        for (int i = 0; i < threads; i++) {
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.deposit(USER_ID, new DepositRequest(AMOUNT), "race-key");
                } catch (Throwable t) {
                    // losing threads will throw — documented behaviour, not suppressed
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown();
        assertThat(done.await(15, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(AMOUNT);
        assertThat(transactionRepository.count()).isEqualTo(1);
    }

    @Test
    void concurrentTrades_partialFulfillment_exactlyNSucceed() throws InterruptedException {
        // Wallet funded for exactly 3 trades; 6 threads race.
        // Pessimistic lock serialises them — first 3 succeed, last 3 get InsufficientFunds.
        int canSucceed  = 3;
        int totalThreads = 6;
        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID,
                new DepositRequest(AMOUNT.multiply(new BigDecimal(canSucceed))), "dep-seed");

        CountDownLatch ready = new CountDownLatch(totalThreads);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done  = new CountDownLatch(totalThreads);
        AtomicInteger succeeded  = new AtomicInteger(0);
        AtomicInteger failed     = new AtomicInteger(0);
        List<Throwable> unexpected = new CopyOnWriteArrayList<>();

        ExecutorService executor = Executors.newFixedThreadPool(totalThreads);
        for (int i = 0; i < totalThreads; i++) {
            final String key = "pt-trade-" + i;
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.trade(USER_ID, new TradeRequest(AMOUNT), key);
                    succeeded.incrementAndGet();
                } catch (InsufficientFundsException e) {
                    failed.incrementAndGet();
                } catch (Throwable t) {
                    unexpected.add(t);
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown();
        assertThat(done.await(15, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        assertThat(unexpected).isEmpty();
        assertThat(succeeded.get()).isEqualTo(canSucceed);
        assertThat(failed.get()).isEqualTo(totalThreads - canSucceed);
        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(BigDecimal.ZERO);
        assertThat(transactionRepository.count()).isEqualTo(1 + canSucceed); // seed + successful trades
    }

    @Test
    void concurrentDepositsAndTrades_exactAccountingHolds() throws InterruptedException {
        // Deposits always succeed; trades may fail with InsufficientFunds.
        // Regardless of interleaving, final balance must equal
        // seed + Σ(deposits) - Σ(successful trades).
        int depositThreads = 5;
        int tradeThreads   = 5;
        BigDecimal depositAmount = new BigDecimal("100.00");
        BigDecimal tradeAmount   = new BigDecimal("80.00");
        BigDecimal seed = tradeAmount.multiply(new BigDecimal(tradeThreads)); // enough for all trades

        walletService.createWallet(USER_ID);
        walletService.deposit(USER_ID, new DepositRequest(seed), "seed");

        int total = depositThreads + tradeThreads;
        CountDownLatch ready = new CountDownLatch(total);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done  = new CountDownLatch(total);
        AtomicInteger successfulTrades = new AtomicInteger(0);
        List<Throwable> unexpected = new CopyOnWriteArrayList<>();

        ExecutorService executor = Executors.newFixedThreadPool(total);

        for (int i = 0; i < depositThreads; i++) {
            final String key = "mix-dep-" + i;
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.deposit(USER_ID, new DepositRequest(depositAmount), key);
                } catch (Throwable t) {
                    unexpected.add(t);
                } finally {
                    done.countDown();
                }
            });
        }

        for (int i = 0; i < tradeThreads; i++) {
            final String key = "mix-trade-" + i;
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.trade(USER_ID, new TradeRequest(tradeAmount), key);
                    successfulTrades.incrementAndGet();
                } catch (InsufficientFundsException e) {
                    // acceptable
                } catch (Throwable t) {
                    unexpected.add(t);
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown();
        assertThat(done.await(20, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        assertThat(unexpected).isEmpty();

        BigDecimal totalDeposited = seed.add(depositAmount.multiply(new BigDecimal(depositThreads)));
        BigDecimal totalTraded    = tradeAmount.multiply(new BigDecimal(successfulTrades.get()));
        BigDecimal expectedBalance = totalDeposited.subtract(totalTraded);

        assertThat(walletService.getWallet(USER_ID).balance())
                .isEqualByComparingTo(expectedBalance)
                .isGreaterThanOrEqualTo(BigDecimal.ZERO);
    }

    @Test
    void concurrentWalletCreation_sameUserId_onlyOneWalletPersisted() throws InterruptedException {
        // Same check-then-act gap as idempotency: threads may both pass existsById before
        // either commits. The DB PK constraint rejects the second INSERT.
        // Losing threads get DataIntegrityViolationException; winning thread sets balance to 0.
        int threads = 5;
        CountDownLatch ready = new CountDownLatch(threads);
        CountDownLatch start = new CountDownLatch(1);
        CountDownLatch done  = new CountDownLatch(threads);
        AtomicInteger succeeded = new AtomicInteger(0);

        ExecutorService executor = Executors.newFixedThreadPool(threads);
        for (int i = 0; i < threads; i++) {
            executor.submit(() -> {
                try {
                    ready.countDown();
                    start.await();
                    walletService.createWallet(USER_ID);
                    succeeded.incrementAndGet();
                } catch (Throwable t) {
                    // WalletAlreadyExistsException or DataIntegrityViolationException — both acceptable
                } finally {
                    done.countDown();
                }
            });
        }

        ready.await();
        start.countDown();
        assertThat(done.await(15, TimeUnit.SECONDS)).isTrue();
        executor.shutdown();

        // One wallet for USER_ID exists — not a total-count assertion (other tests' data may be present)
        assertThat(walletRepository.findById(USER_ID)).isPresent();
        assertThat(walletService.getWallet(USER_ID).balance()).isEqualByComparingTo(BigDecimal.ZERO);
        assertThat(succeeded.get()).isEqualTo(1);
    }
}
