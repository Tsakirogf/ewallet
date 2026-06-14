# Changelog

All notable changes to this project will be documented in this file.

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
