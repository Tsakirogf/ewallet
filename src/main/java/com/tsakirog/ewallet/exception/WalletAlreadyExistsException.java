package com.tsakirog.ewallet.exception;

public class WalletAlreadyExistsException extends RuntimeException {

    public WalletAlreadyExistsException(String userId) {
        super("Wallet already exists for user: " + userId);
    }
}
