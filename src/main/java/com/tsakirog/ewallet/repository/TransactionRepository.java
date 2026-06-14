package com.tsakirog.ewallet.repository;

import com.tsakirog.ewallet.model.OperationType;
import com.tsakirog.ewallet.model.Transaction;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface TransactionRepository extends JpaRepository<Transaction, UUID> {

    Optional<Transaction> findByUserIdAndTypeAndIdempotencyKey(String userId, OperationType type, String idempotencyKey);

    List<Transaction> findByUserIdOrderByCreatedAtAscSeqAsc(String userId);
}
