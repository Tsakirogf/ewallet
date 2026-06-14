package com.tsakirog.ewallet.exception;

public class InsufficientFundsException extends RuntimeException {

    public InsufficientFundsException(String userId) {
        super("Insufficient funds for user: " + userId);
    }
}
