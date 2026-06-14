# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0] - 2026-06-14

First production-ready release. Delivers a fully layered, tested wallet service with idempotency guarantees and concurrent write safety.

### Added
- **Domain model** — `Wallet` (aggregate root), `Transaction` (append-only audit record), `OperationType` enum
- **Persistence** — Flyway migration `V1` with `CHECK`, `UNIQUE`, and `FK` constraints; `DECIMAL(19,4)` for financial precision
- **Repository layer** — `WalletRepository` with `PESSIMISTIC_WRITE` lock for balance mutations; `TransactionRepository` with idempotency key lookup
- **Service layer** — `WalletService` with `createWallet`, `getWallet`, `deposit`, `trade`; idempotency enforced via DB unique constraint; SHA-256 request hash detects same-key / different-payload conflicts (409)
- **REST API** — `WalletController` with POST `/wallets/{userId}`, GET `/wallets/{userId}`, POST `/wallets/{userId}/deposit`, POST `/wallets/{userId}/trade`; `Idempotency-Key` extracted from HTTP header
- **Error handling** — `GlobalExceptionHandler` mapping all domain exceptions to correct HTTP status codes (404 / 409 / 422 / 400 / 500)
- **Security** — stateless `SecurityConfig` with HTTP Basic; `/actuator/health` open; ready to swap for JWT
- **Test suite** — unit tests (Mockito), component tests (Testcontainers PostgreSQL), end-to-end tests (full HTTP stack); race condition tests covering concurrent deposits, trades, partial fulfilment, and same-key collision
- **Postman collection** — `postman/ewallet.postman_collection.json` with inline test scripts and a sequenced Full Flow folder

## [0.0.6-SNAPSHOT] - 2026-06-14

### Added
- `WalletController` — POST `/wallets/{userId}`, GET `/wallets/{userId}`, POST `/wallets/{userId}/deposit`, POST `/wallets/{userId}/trade`
- `GlobalExceptionHandler` — maps domain exceptions to 404 / 409 / 422 / 400 / 500; handles `MissingRequestHeaderException` to return 400 when `Idempotency-Key` header is absent
- `ErrorResponse` DTO — consistent error envelope with status, error, message, timestamp
- `SecurityConfig` — stateless, CSRF disabled, HTTP Basic placeholder; `/actuator/health` open
- `WalletControllerE2ETest` — 15 end-to-end tests covering full HTTP stack: happy paths, 401, 404, 409, 422, idempotency replay and conflict, missing header, full flow
- `postman/ewallet.postman_collection.json` — Postman collection with Basic Auth, 5 folders (Wallets, Deposits, Trades, Security, Full Flow), inline test scripts

## [0.0.5-SNAPSHOT] - 2026-06-14

### Added
- `WalletService` with `createWallet`, `getWallet`, `deposit`, and `trade` operations
- Idempotency check before acquiring row lock — replays stored result on key match, throws 409 on payload mismatch
- `PESSIMISTIC_WRITE` lock on wallet for all balance mutations to prevent concurrent race conditions
- Domain exceptions: `WalletNotFoundException`, `WalletAlreadyExistsException`, `InsufficientFundsException`, `IdempotencyConflictException`

## [0.0.4-SNAPSHOT] - 2026-06-14

### Added
- Flyway migration `V1` — creates `wallets` and `transactions` tables with constraints (`CHECK`, `UNIQUE`, `FK`) and index on `transactions.user_id`
- `WalletRepository` with `findByIdForUpdate` (`PESSIMISTIC_WRITE`) for safe balance mutations
- `TransactionRepository` with `findByIdempotencyKey` for idempotency lookups

## [0.0.3-SNAPSHOT] - 2026-06-14

### Added
- `DepositRequest` and `TradeRequest` DTOs with Bean Validation (`@NotNull`, `@Positive`)
- `TransactionResponse` and `WalletResponse` DTOs as Java records with static `from()` factory methods

## [0.0.2-SNAPSHOT] - 2026-06-13

### Added
- `Wallet` model with balance, currency, and owner fields
- `Transaction` model representing wallet operations
- `OperationType` enum for categorising transaction types

## [0.0.1-SNAPSHOT] - 2026-06-09

### Added
- Initial project setup with Spring Boot 4.0.6
- Docker Compose configuration
- Maven wrapper
