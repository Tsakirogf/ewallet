package com.tsakirog.ewallet.controller;

import com.tsakirog.ewallet.dto.DepositRequest;
import com.tsakirog.ewallet.dto.TradeRequest;
import com.tsakirog.ewallet.dto.TransactionResponse;
import com.tsakirog.ewallet.dto.WalletResponse;
import com.tsakirog.ewallet.service.WalletService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/wallets")
@RequiredArgsConstructor
public class WalletController {

    private final WalletService walletService;

    @PostMapping("/{userId}")
    public ResponseEntity<WalletResponse> createWallet(@PathVariable String userId) {
        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(walletService.createWallet(userId));
    }

    @GetMapping("/{userId}")
    public ResponseEntity<WalletResponse> getWallet(@PathVariable String userId) {
        return ResponseEntity.ok(walletService.getWallet(userId));
    }

    @PostMapping("/{userId}/deposit")
    public ResponseEntity<TransactionResponse> deposit(
            @PathVariable String userId,
            @RequestBody @Valid DepositRequest request,
            @RequestHeader("Idempotency-Key") String idempotencyKey) {
        return ResponseEntity.ok(walletService.deposit(userId, request, idempotencyKey));
    }

    @PostMapping("/{userId}/trade")
    public ResponseEntity<TransactionResponse> trade(
            @PathVariable String userId,
            @RequestBody @Valid TradeRequest request,
            @RequestHeader("Idempotency-Key") String idempotencyKey) {
        return ResponseEntity.ok(walletService.trade(userId, request, idempotencyKey));
    }

    @GetMapping("/{userId}/transactions")
    public ResponseEntity<List<TransactionResponse>> getTransactions(@PathVariable String userId) {
        return ResponseEntity.ok(walletService.getTransactions(userId));
    }
}
