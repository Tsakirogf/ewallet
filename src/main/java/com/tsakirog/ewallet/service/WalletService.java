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
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.List;

@Service
@RequiredArgsConstructor
public class WalletService {

    private final WalletRepository walletRepository;
    private final TransactionRepository transactionRepository;

    @Transactional
    public WalletResponse createWallet(String userId) {
        if (walletRepository.existsById(userId)) {
            throw new WalletAlreadyExistsException(userId);
        }
        try {
            return WalletResponse.from(walletRepository.saveAndFlush(new Wallet(userId)));
        } catch (DataIntegrityViolationException e) {
            // Concurrent creation: another thread inserted the same userId between our existsById check and INSERT
            throw new WalletAlreadyExistsException(userId);
        }
    }

    @Transactional(readOnly = true)
    public WalletResponse getWallet(String userId) {
        return WalletResponse.from(findWallet(userId));
    }

    @Transactional(readOnly = true)
    public List<TransactionResponse> getTransactions(String userId) {
        findWallet(userId); // 404 if wallet does not exist
        return transactionRepository.findByUserIdOrderByCreatedAtAscSeqAsc(userId)
                .stream()
                .map(TransactionResponse::from)
                .toList();
    }

    @Transactional
    public TransactionResponse deposit(String userId, DepositRequest request, String idempotencyKey) {
        String requestHash = hash(userId, OperationType.DEPOSIT, request.amount());

        var existing = transactionRepository.findByUserIdAndTypeAndIdempotencyKey(userId, OperationType.DEPOSIT, idempotencyKey);
        if (existing.isPresent()) {
            return replayOrConflict(existing.get(), requestHash, idempotencyKey);
        }

        Wallet wallet = findWalletForUpdate(userId);

        // Re-check under lock: a concurrent thread may have committed between our pre-check and acquiring the lock
        existing = transactionRepository.findByUserIdAndTypeAndIdempotencyKey(userId, OperationType.DEPOSIT, idempotencyKey);
        if (existing.isPresent()) {
            return replayOrConflict(existing.get(), requestHash, idempotencyKey);
        }

        wallet.setBalance(wallet.getBalance().add(request.amount()));
        return TransactionResponse.from(recordTransaction(wallet, OperationType.DEPOSIT, request.amount(), idempotencyKey, requestHash));
    }

    @Transactional
    public TransactionResponse trade(String userId, TradeRequest request, String idempotencyKey) {
        String requestHash = hash(userId, OperationType.TRADE, request.amount());

        var existing = transactionRepository.findByUserIdAndTypeAndIdempotencyKey(userId, OperationType.TRADE, idempotencyKey);
        if (existing.isPresent()) {
            return replayOrConflict(existing.get(), requestHash, idempotencyKey);
        }

        Wallet wallet = findWalletForUpdate(userId);

        // Re-check under lock: a concurrent thread may have committed between our pre-check and acquiring the lock
        existing = transactionRepository.findByUserIdAndTypeAndIdempotencyKey(userId, OperationType.TRADE, idempotencyKey);
        if (existing.isPresent()) {
            return replayOrConflict(existing.get(), requestHash, idempotencyKey);
        }

        if (wallet.getBalance().compareTo(request.amount()) < 0) {
            throw new InsufficientFundsException(userId);
        }
        wallet.setBalance(wallet.getBalance().subtract(request.amount()));
        return TransactionResponse.from(recordTransaction(wallet, OperationType.TRADE, request.amount(), idempotencyKey, requestHash));
    }

    private TransactionResponse replayOrConflict(Transaction existing, String requestHash, String idempotencyKey) {
        if (!existing.getRequestHash().equals(requestHash)) {
            throw new IdempotencyConflictException(idempotencyKey);
        }
        return TransactionResponse.from(existing);
    }

    private Transaction recordTransaction(Wallet wallet, OperationType type, BigDecimal amount, String idempotencyKey, String requestHash) {
        Transaction tx = new Transaction();
        tx.setUserId(wallet.getUserId());
        tx.setType(type);
        tx.setAmount(amount);
        tx.setBalanceAfter(wallet.getBalance());
        tx.setIdempotencyKey(idempotencyKey);
        tx.setRequestHash(requestHash);
        walletRepository.save(wallet);
        return transactionRepository.save(tx);
    }

    private Wallet findWallet(String userId) {
        return walletRepository.findById(userId)
                .orElseThrow(() -> new WalletNotFoundException(userId));
    }

    private Wallet findWalletForUpdate(String userId) {
        return walletRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new WalletNotFoundException(userId));
    }

    private String hash(String userId, OperationType type, BigDecimal amount) {
        try {
            String input = userId + ":" + type.name() + ":" + amount.toPlainString();
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(input.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 not available", e);
        }
    }
}
