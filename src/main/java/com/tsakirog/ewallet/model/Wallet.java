package com.tsakirog.ewallet.model;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;
import org.springframework.data.domain.Persistable;

import java.math.BigDecimal;
import java.time.Instant;

@Entity
@Table(name = "wallets")
@Getter
@Setter
@NoArgsConstructor
public class Wallet implements Persistable<String> {

    @Id
    @Column(name = "user_id")
    private String userId;

    @Column(nullable = false, precision = 19, scale = 4)
    private BigDecimal balance = BigDecimal.ZERO;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    // Tracks whether this instance came from the application (new INSERT) or the DB (loaded).
    // Persistable forces Spring Data JPA to call persist() instead of merge() for new entities
    // so that concurrent creations with the same userId surface a DataIntegrityViolationException
    // rather than silently succeeding via an UPDATE.
    @Transient
    private boolean isNew = true;

    public Wallet(String userId) {
        this.userId = userId;
        this.balance = BigDecimal.ZERO;
    }

    @Override
    public String getId() {
        return userId;
    }

    @Override
    public boolean isNew() {
        return isNew;
    }

    @PostLoad
    @PostPersist
    void markNotNew() {
        this.isNew = false;
    }

    @PrePersist
    void onCreate() {
        createdAt = updatedAt = Instant.now();
    }

    @PreUpdate
    void onUpdate() {
        updatedAt = Instant.now();
    }
}
