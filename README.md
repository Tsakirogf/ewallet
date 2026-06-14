# eWallet

A Spring Boot service that manages user wallets and financial transactions with idempotency guarantees.

## Tech Stack

| Layer | Technology |
|---|---|
| Runtime | Java 21 |
| Framework | Spring Boot 4.0.6 |
| Persistence | Spring Data JPA + PostgreSQL |
| Migrations | Flyway |
| Security | Spring Security |
| Infra | Docker Compose |

## Getting Started

**Prerequisites:** Java 21, Docker

```bash
./mvnw spring-boot:run
```

Docker Compose starts PostgreSQL automatically via the `spring-boot-docker-compose` integration.

## Analysis

### Problem Statement

A trading platform needs a reliable wallet service to track user balances and record every financial operation that mutates them. The service must be safe to call from retry-prone upstream clients — a deposit or trade that is submitted twice must settle exactly once.

### Key Requirements

- **Balance management** — each user owns exactly one wallet; the balance must never go negative
- **Idempotency** — every mutating request carries an idempotency key; a duplicate request returns the stored result rather than re-executing
- **Conflict detection** — a request reusing a key with a different payload must be rejected (HTTP 409)
- **Audit trail** — every balance change is recorded as an immutable `Transaction` row
- **Operation types** — initial scope covers `DEPOSIT` and `TRADE`

### Main Decisions

#### Aggregate Root: `Wallet`

`Wallet` is the aggregate root of the domain. All operations that mutate balance — deposits, trades — are expressed as commands on the wallet, not directly on transactions.

**Consequences:**
- `Transaction` has no public mutating methods; it is created by the wallet operation and treated as an append-only record
- The service layer always loads `Wallet` first, applies the business rule (e.g. check balance, compute new balance), then persists both the updated `Wallet` and the new `Transaction` within the same DB transaction
- `Transaction.userId` is a plain foreign key rather than a JPA `@ManyToOne` back-reference — transactions are read independently for history queries and do not need to navigate back to the wallet

**Trade-off:** keeping `Transaction` outside the `Wallet` aggregate (no `@OneToMany` collection) avoids loading the full history every time a balance is read, which would be prohibitive at scale.

### Constraints

- Balance stored as `DECIMAL(19,4)` — avoids floating-point rounding errors for financial arithmetic
- Idempotency enforced at the DB level (unique constraint on `idempotency_key`) — survives concurrent retries without application-level locking
- `Transaction.createdAt` is immutable (`updatable = false`) — preserves the original timestamp on replays

---

## Design

### Domain Model

```
Wallet
  userId        PK (String — external identity provider ID)
  balance       DECIMAL(19,4), default 0
  createdAt     Instant
  updatedAt     Instant

Transaction
  id            UUID (auto-generated)
  userId        FK → Wallet
  type          OperationType {DEPOSIT, TRADE}
  amount        DECIMAL(19,4)
  balanceAfter  DECIMAL(19,4)   snapshot after the operation
  idempotencyKey String UNIQUE
  requestHash   String          SHA-256 of the request body
  createdAt     Instant
```

### Idempotency Flow

```
Client  →  POST /wallets/{userId}/deposit  (Idempotency-Key: <key>)
              │
              ▼
         Lookup Transaction by idempotency_key
              │
     ┌────────┴──────────────────────────┐
   found                              not found
     │                                    │
  compare requestHash               execute deposit
     │                               write Transaction
  match  →  return stored result    return result
  mismatch  →  409 Conflict
```

### Layered Architecture (planned)

```
Controller  →  Service  →  Repository
                  │
            @Transactional boundary
            optimistic lock on Wallet.version (to be added)
```

The service layer owns the transaction boundary. The controller maps HTTP concerns (idempotency header extraction, error mapping). Repositories are thin Spring Data interfaces.

### DTOs

Request and response objects are Java records. Key choices:

- `DepositRequest` / `TradeRequest` carry only `amount` (`@NotNull @Positive`); the idempotency key travels as an `Idempotency-Key` HTTP header, keeping the request body free of infrastructure concerns
- The two request types are kept separate even though they are currently identical — deposit and trade are distinct operations and are likely to diverge
- `TransactionResponse` and `WalletResponse` expose static `from()` factory methods that map directly from the JPA entity, keeping the mapping logic co-located with the DTO rather than spread across the service layer

### Database Schema (managed by Flyway)

Migration files live under `src/main/resources/db/migration/` and run automatically on startup.
