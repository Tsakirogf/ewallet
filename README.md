# eWallet

A Spring Boot service that manages user wallets and financial transactions with idempotency guarantees.

## Quick Start

**Run the app** — requires Docker

```bash
docker compose up
```

API at `http://localhost:8080` · credentials `user` / `changeme`

---

**Run the JVM tests** — requires Java 21 + Docker (Testcontainers handles the DB)

```bash
./mvnw test
```

---

**Run Robot Framework acceptance tests** — requires Docker

```bash
docker compose --profile test up --abort-on-container-exit --exit-code-from robot
```

Starts the full stack, runs all suites, exits with Robot's exit code. Report at `robot/results/report.html`.

**Against an already-running app:**

```bash
# one-time setup
python3 -m venv robot/.venv
robot/.venv/bin/pip install -r robot/requirements.txt

# run
robot/.venv/bin/robot --outputdir robot/results robot/tests/
```

---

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

**Prerequisites:** Docker

### Run the app

```bash
docker compose up
```

Starts PostgreSQL and the Spring Boot app. The app is available at `http://localhost:8080` once healthy.

### Run the Robot Framework acceptance tests

```bash
docker compose --profile test up --abort-on-container-exit --exit-code-from robot
```

Starts PostgreSQL → waits until healthy → starts the app → waits until healthy → runs all Robot Framework suites. Exit code mirrors the Robot result (0 = all passed). HTML report is written to `robot/results/report.html`.

### Run tests against an already-running app

```bash
robot --outputdir robot/results robot/tests/
```

### Run the JVM test suite (unit + component + MockMvc E2E)

**Prerequisites:** Java 21, Docker (for Testcontainers)

```bash
./mvnw test
```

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

Three test tiers, each with a distinct purpose:

| Tier | Technology | Scope |
|---|---|---|
| Unit | JUnit 5 + Mockito | Business logic only — repositories mocked |
| Component / E2E (JVM) | `@SpringBootTest` + Testcontainers | Full stack — real PostgreSQL, real Flyway schema, real HTTP via MockMvc |
| E2E (black-box) | Robot Framework | Service running live — real HTTP, real DB, race conditions via concurrent threads |

**Unit tests** (`WalletServiceTest`) run fast and prove every branch of the service logic in isolation: correct balance arithmetic, all exception paths, replay/conflict discrimination, and hash sensitivity. Mocking the repositories means these tests never touch a database and complete in milliseconds.

**Component tests** (`WalletServiceComponentTest`) prove that the unit-tested logic holds end-to-end against the same database engine and schema that production uses. They cover things that mocks cannot verify: `@Transactional` rollback on failure, Flyway-applied `CHECK` constraints, the `UNIQUE` idempotency constraint under concurrent load, and the pessimistic lock preventing lost updates.

### Why Testcontainers

The component tests need a real PostgreSQL instance. The alternatives and why they were rejected:

- **H2 in-memory** — H2 is not PostgreSQL. It does not enforce `CHECK` constraints the same way, does not support `SELECT ... FOR UPDATE` semantics identically, and diverges on `DECIMAL` precision edge cases. A test suite that passes on H2 but fails on Postgres gives false confidence. Based on the fact that the assessment explicitly mentions "An in-memory DB (H2) is fine", not mandatory I choose Posgress to mitigate a red herring.
- **Shared test database** — requires manual setup on every machine and CI runner, drifts from the Flyway schema over time, and introduces test-order dependencies when state leaks between runs.
- **Testcontainers** — spins up a real `postgres:latest` container per test run, applies Flyway migrations from scratch, and tears it down cleanly. Every run starts from a known state. No external setup required beyond a running Docker daemon.

### Shared container

A single `TestcontainersConfiguration` class declares the `PostgreSQLContainer` bean with `@ServiceConnection`. Spring's test context cache reuses the same container across `EwalletApplicationTests` and `WalletServiceComponentTest`, so the Docker container starts once per `mvn test` invocation.

### Running the JVM tests

```bash
./mvnw test
```

### Running the Robot Framework tests

**Prerequisites:** Python 3.9+, service running on `http://localhost:8080`.

```bash
# one-time setup (use a venv to avoid system-package conflicts)
python3 -m venv robot/.venv
robot/.venv/bin/pip install -r robot/requirements.txt

# run all suites
robot/.venv/bin/robot --outputdir robot/results robot/tests/

# run a single suite
robot/.venv/bin/robot --outputdir robot/results robot/tests/05_race_conditions.robot
```

Results (HTML report + log) land in `robot/results/`.

To point at a different host:
```bash
robot/.venv/bin/robot --variable BASE_URL:http://staging:8080 --outputdir robot/results robot/tests/
```

### Suite layout

| File | What it tests |
|---|---|
| `01_wallets.robot` | Create, get, duplicate, balance reflects deposits |
| `02_deposits.robot` | Happy path, validation, 404, idempotency replay/conflict, user-scoped keys |
| `03_trades.robot` | Happy path, insufficient funds, empty wallet, replay, key not consumed on 422 |
| `04_security.robot` | Unauthenticated, wrong password/username, valid credentials |
| `05_race_conditions.robot` | Concurrent deposits (same key / unique keys), concurrent trades partial fulfillment, concurrent wallet creation (same/different users), mixed accounting, balance never negative under maximum concurrency |
| `06_user_journey.robot` | End-to-end business flows: onboarding, trading session, top-up recovery, multi-user isolation, client retry resilience |
| `07_balance_integrity.robot` | Balance invariants: Σdeposits − Σtrades = balance, fractional precision, sequential drain, running balance per trade response, large deposit + many small trades |
| `08_idempotency_contracts.robot` | Idempotency as acceptance criteria: replay returns same record, different keys are independent, payload conflict returns 409, user-scoped keys, operation-type scope, multiple replays |

### Notable corner cases covered

- **Hash binds to `userId` and operation type** — a key used by user A cannot be replayed by user B, and a deposit key cannot be silently executed as a trade
- **`BigDecimal` scale sensitivity** — `"100"` and `"100.00"` produce different hashes via `toPlainString()`; clients must send the same numeric representation on retry
- **Failed trade does not consume the idempotency key** — a key that produced `InsufficientFundsException` remains free to retry after a top-up
- **Concurrent trades with exactly enough balance for one** — proves the pessimistic lock serialises writes so the balance never goes negative and exactly one `InsufficientFundsException` is raised
