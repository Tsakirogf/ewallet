CREATE TABLE wallets (
    user_id     VARCHAR(255)   NOT NULL,
    balance     NUMERIC(19, 4) NOT NULL DEFAULT 0,
    created_at  TIMESTAMPTZ    NOT NULL,
    updated_at  TIMESTAMPTZ    NOT NULL,
    CONSTRAINT pk_wallets PRIMARY KEY (user_id),
    CONSTRAINT chk_wallets_balance_non_negative CHECK (balance >= 0)
);

CREATE TABLE transactions (
    id              UUID           NOT NULL,
    seq             BIGINT         GENERATED ALWAYS AS IDENTITY,
    user_id         VARCHAR(255)   NOT NULL,
    type            VARCHAR(50)    NOT NULL,
    amount          NUMERIC(19, 4) NOT NULL,
    balance_after   NUMERIC(19, 4) NOT NULL,
    idempotency_key VARCHAR(255)   NOT NULL,
    request_hash    VARCHAR(64)    NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL,
    CONSTRAINT pk_transactions                PRIMARY KEY (id),
    CONSTRAINT uq_transactions_user_type_idem UNIQUE (user_id, type, idempotency_key),
    CONSTRAINT fk_transactions_wallet         FOREIGN KEY (user_id) REFERENCES wallets (user_id),
    CONSTRAINT chk_transactions_amount        CHECK (amount > 0)
);

CREATE INDEX idx_transactions_user_id ON transactions (user_id);
