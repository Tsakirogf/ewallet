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

#### Pessimistic locking on balance mutations

All operations that mutate the wallet balance acquire a `PESSIMISTIC_WRITE` lock (`SELECT ... FOR UPDATE`) before reading the balance. Without it, two concurrent requests on the same wallet would both read the same balance, compute independent new values, and the last write would win — silently discarding the other operation:

```
Thread A (deposit +100):  read balance=500
Thread B (trade   -200):  read balance=500
Thread A:                 write balance=600
Thread B:                 write balance=300  ← deposit never happened
```

The lock forces Thread B to block until Thread A commits, serialising access to the same wallet row.

**Why not optimistic locking (`@Version`)?** Optimistic locking detects conflicts after the fact — the second writer gets an `OptimisticLockException` at commit time and must retry. For a financial service where concurrent requests on the same wallet are expected, failing and retrying produces worse behaviour than serialising at the DB level. Pessimistic locking is the right default here.

#### Security: HTTP Basic placeholder — no user management

The service has **no user management and no real authentication**. Spring Security is configured with a single hardcoded application user (`user` / `changeme`). Every caller that knows these credentials can operate on any wallet.

This is intentional for the current scope. What is deliberately out of scope:

- User registration, login, or profile endpoints
- Per-user identity tokens (JWT, OAuth2, API keys)
- Authorisation rules that prevent user A from accessing user B's wallet

In a production system this layer would be replaced by a JWT filter (or an OAuth2 resource server) that validates a bearer token and binds the authenticated subject to the `userId` path variable, so a user can only access their own wallet.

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
            PESSIMISTIC_WRITE lock on Wallet before mutation
```

The service layer owns the transaction boundary. The controller maps HTTP concerns (idempotency header extraction, error mapping). Repositories are thin Spring Data interfaces.

### DTOs

Request and response objects are Java records. Key choices:

- `DepositRequest` / `TradeRequest` carry only `amount` (`@NotNull @Positive`); the idempotency key travels as an `Idempotency-Key` HTTP header, keeping the request body free of infrastructure concerns
- The two request types are kept separate even though they are currently identical — deposit and trade are distinct operations and are likely to diverge
- `TransactionResponse` and `WalletResponse` expose static `from()` factory methods that map directly from the JPA entity, keeping the mapping logic co-located with the DTO rather than spread across the service layer

### Database Schema (managed by Flyway)

Migration files live under `src/main/resources/db/migration/` and run automatically on startup.

---

## Testing

### Strategy

Two test tiers, each with a distinct purpose:

| Tier | Annotation | Scope |
|---|---|---|
| Unit | `@ExtendWith(MockitoExtension.class)` | Business logic only — repositories mocked |
| Component | `@SpringBootTest` + Testcontainers | Full stack — real PostgreSQL, real Flyway schema |

**Unit tests** (`WalletServiceTest`) run fast and prove every branch of the service logic in isolation: correct balance arithmetic, all exception paths, replay/conflict discrimination, and hash sensitivity. Mocking the repositories means these tests never touch a database and complete in milliseconds.

**Component tests** (`WalletServiceComponentTest`) prove that the unit-tested logic holds end-to-end against the same database engine and schema that production uses. They cover things that mocks cannot verify: `@Transactional` rollback on failure, Flyway-applied `CHECK` constraints, the `UNIQUE` idempotency constraint under concurrent load, and the pessimistic lock preventing lost updates.

### Why Testcontainers

The component tests need a real PostgreSQL instance. The alternatives and why they were rejected:

- **H2 in-memory** — H2 is not PostgreSQL. It does not enforce `CHECK` constraints the same way, does not support `SELECT ... FOR UPDATE` semantics identically, and diverges on `DECIMAL` precision edge cases. A test suite that passes on H2 but fails on Postgres gives false confidence. Based on the fact that the assessment explicitly mentions "An in-memory DB (H2) is fine", not mandatory I choose Posgress to mitigate a red herring.
- **Shared test database** — requires manual setup on every machine and CI runner, drifts from the Flyway schema over time, and introduces test-order dependencies when state leaks between runs.
- **Testcontainers** — spins up a real `postgres:latest` container per test run, applies Flyway migrations from scratch, and tears it down cleanly. Every run starts from a known state. No external setup required beyond a running Docker daemon.

### Shared container

A single `TestcontainersConfiguration` class declares the `PostgreSQLContainer` bean with `@ServiceConnection`. Spring's test context cache reuses the same container across `EwalletApplicationTests` and `WalletServiceComponentTest`, so the Docker container starts once per `mvn test` invocation.

### Notable corner cases covered

- **Hash binds to `userId` and operation type** — a key used by user A cannot be replayed by user B, and a deposit key cannot be silently executed as a trade
- **`BigDecimal` scale sensitivity** — `"100"` and `"100.00"` produce different hashes via `toPlainString()`; clients must send the same numeric representation on retry
- **Failed trade does not consume the idempotency key** — a key that produced `InsufficientFundsException` remains free to retry after a top-up
- **Concurrent trades with exactly enough balance for one** — proves the pessimistic lock serialises writes so the balance never goes negative and exactly one `InsufficientFundsException` is raised
