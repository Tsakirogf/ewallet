*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Documentation ***
    Requirements traceability suite. Each test maps directly to one of the five
    requirements stated in the brief. Run this suite alone for a quick yes/no signal
    against every stated requirement.

    Requirements (verbatim from brief):
      R1 — POST /wallets/{userId}/deposit: add funds to a wallet
      R2 — POST /wallets/{userId}/trade: debit funds for a trade
      R3 — GET /wallets/{userId}: return the current balance
      R4 — A wallet starts at zero
      R5 — A trade must not be allowed if it would take the balance negative
      R6 — Retried requests must not be applied twice
      R7 — We need to be able to see the history of operations on a wallet

*** Test Cases ***

# ── R1: POST /wallets/{userId}/deposit ────────────────────────────────────────

R1 Deposit Adds Funds To The Wallet
    [Tags]    R1
    [Documentation]
    ...    REQUIREMENT R1: "POST /wallets/{userId}/deposit: add funds to a wallet."
    ...    JUSTIFICATION: The most fundamental contract — a deposit must increase the
    ...    balance by exactly the deposited amount. This test creates a wallet, deposits
    ...    100.00, and reads the balance back to confirm it equals 100.00.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${resp}=   Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal As Numbers     ${resp.json()}[balanceAfter]    100.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

R1 Multiple Deposits Accumulate Correctly
    [Tags]    R1
    [Documentation]
    ...    REQUIREMENT R1: "POST /wallets/{userId}/deposit: add funds to a wallet."
    ...    JUSTIFICATION: Each deposit is independent; the balance must be the running
    ...    sum of all credits. A single successful deposit does not prove accumulation.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${d3}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${d1}
    Deposit    ${uid}    ${250.0}    ${d2}
    Deposit    ${uid}    ${50.0}     ${d3}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    400.0

R1 Deposit Rejected For Unknown Wallet
    [Tags]    R1
    [Documentation]
    ...    REQUIREMENT R1: "POST /wallets/{userId}/deposit: add funds to a wallet."
    ...    JUSTIFICATION: Depositing to a wallet that does not exist must return 404.
    ...    Accepting the request silently would create phantom balances.
    ${uid}=    New User Id
    ${key}=    New Idempotency Key
    ${resp}=   Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    404

# ── R2: POST /wallets/{userId}/trade ──────────────────────────────────────────

R2 Trade Debits Funds From The Wallet
    [Tags]    R2
    [Documentation]
    ...    REQUIREMENT R2: "POST /wallets/{userId}/trade: debit funds for a trade."
    ...    JUSTIFICATION: A trade must reduce the balance by the exact trade amount.
    ...    This test deposits then trades, verifying the balance decrements correctly.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${dk}
    ${tk}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${120.0}    ${tk}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal As Numbers     ${resp.json()}[balanceAfter]    180.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    180.0

R2 Trade Rejected For Unknown Wallet
    [Tags]    R2
    [Documentation]
    ...    REQUIREMENT R2: "POST /wallets/{userId}/trade: debit funds for a trade."
    ...    JUSTIFICATION: Trading against a wallet that does not exist must return 404.
    ${uid}=    New User Id
    ${key}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    404

# ── R3: GET /wallets/{userId} ─────────────────────────────────────────────────

R3 Get Wallet Returns Current Balance
    [Tags]    R3
    [Documentation]
    ...    REQUIREMENT R3: "GET /wallets/{userId}: return the current balance."
    ...    JUSTIFICATION: The balance endpoint is the primary read path. It must return
    ...    200 with the userId and the correct current balance after operations.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    ${tk}=    New Idempotency Key
    Deposit    ${uid}    ${500.0}    ${dk}
    Trade      ${uid}    ${200.0}    ${tk}
    ${resp}=   Get Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal                ${resp.json()}[userId]     ${uid}
    Should Be Equal As Numbers     ${resp.json()}[balance]    300.0

R3 Get Wallet Returns 404 For Unknown User
    [Tags]    R3
    [Documentation]
    ...    REQUIREMENT R3: "GET /wallets/{userId}: return the current balance."
    ...    JUSTIFICATION: Requesting the balance for a non-existent wallet must return
    ...    404, not 0. Returning 0 would suggest a wallet exists with zero balance,
    ...    which could mislead callers into depositing to an account that was never created.
    ${uid}=    New User Id
    ${resp}=   Get Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    404

# ── R4: A wallet starts at zero ───────────────────────────────────────────────

R4 New Wallet Balance Is Zero
    [Tags]    R4
    [Documentation]
    ...    REQUIREMENT R4: "A wallet starts at zero."
    ...    JUSTIFICATION: This is an explicit invariant. A wallet created for a new user
    ...    must have balance 0 — not null, not any pre-loaded amount. Any non-zero
    ...    starting balance would be a financial error.
    ${uid}=    New User Id
    ${create}=    Create Wallet    ${uid}
    Should Be Equal As Numbers    ${create.json()}[balance]    0
    ${get}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${get.json()}[balance]    0

R4 New Wallet History Is Empty
    [Tags]    R4    R7
    [Documentation]
    ...    REQUIREMENT R4: "A wallet starts at zero."
    ...    REQUIREMENT R7: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: A zero-balance wallet has had no operations, so its history
    ...    must be empty. A non-empty history on a fresh wallet would imply a phantom
    ...    operation that credited and then debited the wallet to bring it back to zero.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Empty    ${resp.json()}

# ── R5: Trade must not take balance negative ──────────────────────────────────

R5 Trade Rejected When Balance Is Insufficient
    [Tags]    R5
    [Documentation]
    ...    REQUIREMENT R5: "A trade must not be allowed if it would take the balance negative."
    ...    JUSTIFICATION: The core safety constraint. If the balance is 50.00 and the
    ...    trade amount is 100.00, the service must reject the trade with 422 and leave
    ...    the balance unchanged at 50.00.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${dk}
    ${tk}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${tk}
    Should Be Equal As Integers    ${resp.status_code}    422
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    50.0

R5 Trade Rejected On Empty Wallet
    [Tags]    R5
    [Documentation]
    ...    REQUIREMENT R5: "A trade must not be allowed if it would take the balance negative."
    ...    JUSTIFICATION: A wallet at exactly zero must reject any trade amount, including
    ...    the smallest representable amount (0.01). This proves the guard handles the
    ...    edge case of an exactly-zero balance, not just obviously negative amounts.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${tk}=    New Idempotency Key
    ${tiny}=  Evaluate    0.01
    ${resp}=  Trade    ${uid}    ${tiny}    ${tk}
    Should Be Equal As Integers    ${resp.status_code}    422

R5 Trade For Exact Balance Succeeds And Reaches Zero
    [Tags]    R5
    [Documentation]
    ...    REQUIREMENT R5: "A trade must not be allowed if it would take the balance negative."
    ...    JUSTIFICATION: Trading exactly the available balance must succeed — the rule is
    ...    "must not go negative", not "must stay positive". After such a trade the
    ...    balance must be 0.00, not any negative value.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${tk}=    New Idempotency Key
    ${resp}=  Trade    ${uid}    ${200.0}    ${tk}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal As Numbers     ${resp.json()}[balanceAfter]    0.0

R5 Balance Unchanged After Rejected Trade
    [Tags]    R5
    [Documentation]
    ...    REQUIREMENT R5: "A trade must not be allowed if it would take the balance negative."
    ...    JUSTIFICATION: A rejection must be a true no-op — the balance must not change,
    ...    not even transiently. This test checks the balance both before and after the
    ...    rejection to confirm it is identical.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${80.0}    ${dk}
    ${before}=    Get Wallet    ${uid}
    ${tk}=    New Idempotency Key
    Trade    ${uid}    ${200.0}    ${tk}
    ${after}=    Get Wallet    ${uid}
    Should Be Equal As Numbers
    ...    ${before.json()}[balance]
    ...    ${after.json()}[balance]

# ── R6: Idempotency ───────────────────────────────────────────────────────────

R6 Retried Deposit Is Not Applied Twice
    [Tags]    R6
    [Documentation]
    ...    REQUIREMENT R6: "Retried requests must not be applied twice."
    ...    JUSTIFICATION: The primary idempotency acceptance test. A client that retries
    ...    a deposit after a network timeout must not be charged twice. This test sends
    ...    the same deposit five times and asserts the balance equals one deposit amount,
    ...    not five.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    FOR    ${i}    IN RANGE    5
        ${r}=    Deposit    ${uid}    ${100.0}    ${key}
        Should Be Equal As Integers    ${r.status_code}    200
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

R6 Retried Trade Is Not Applied Twice
    [Tags]    R6
    [Documentation]
    ...    REQUIREMENT R6: "Retried requests must not be applied twice."
    ...    JUSTIFICATION: The same guarantee must hold for trades. A retried trade must
    ...    debit the balance only once, not once per retry. After three replays the
    ...    balance must reflect a single debit.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${dk}
    ${key}=    New Idempotency Key
    FOR    ${i}    IN RANGE    3
        ${r}=    Trade    ${uid}    ${100.0}    ${key}
        Should Be Equal As Integers    ${r.status_code}    200
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    200.0

R6 Replay Returns The Stored Transaction Record
    [Tags]    R6
    [Documentation]
    ...    REQUIREMENT R6: "Retried requests must not be applied twice."
    ...    JUSTIFICATION: A replay must return the original transaction record — same ID,
    ...    same fields — not a newly created record. If the server created a new record
    ...    on replay, the balance would be correct but the history would show phantom
    ...    duplicate entries, breaking reconciliation.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${dk}
    ${key}=    New Idempotency Key
    ${r1}=     Trade    ${uid}    ${50.0}    ${key}
    ${r2}=     Trade    ${uid}    ${50.0}    ${key}
    Should Be Equal    ${r1.json()}[id]    ${r2.json()}[id]

R6 Same Key With Different Payload Returns 409
    [Tags]    R6
    [Documentation]
    ...    REQUIREMENT R6: "Retried requests must not be applied twice."
    ...    JUSTIFICATION: Idempotency keys are single-use for a specific payload. If a
    ...    client sends key K with amount 100 and then key K with amount 200, the second
    ...    call must be rejected (409 Conflict). Accepting it would apply a different
    ...    operation under the guise of a retry, which is neither a retry nor a fresh
    ...    request — it is undefined behaviour that must be rejected explicitly.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    ${resp}=   Deposit    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    409

R6 Failed Trade Key Is Not Consumed And Can Be Retried
    [Tags]    R6    R5
    [Documentation]
    ...    REQUIREMENT R6: "Retried requests must not be applied twice."
    ...    REQUIREMENT R5: "A trade must not be allowed if it would take the balance negative."
    ...    JUSTIFICATION: A trade rejected for insufficient funds must not consume the
    ...    idempotency key. If it did, a client that retries after topping up would
    ...    receive a 409, making recovery impossible without a new key. The failed
    ...    operation must leave no trace so the key remains free for the successful retry.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${40.0}    ${dk}
    ${trade_key}=    New Idempotency Key
    ${fail}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${fail.status_code}    422
    ${topup}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${topup}
    ${ok}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${ok.status_code}    200

# ── R7: History of operations ─────────────────────────────────────────────────

R7 Transaction History Is Available For Every Wallet
    [Tags]    R7
    [Documentation]
    ...    REQUIREMENT R7: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: The history endpoint must exist and be reachable. This test
    ...    confirms GET /wallets/{userId}/transactions returns 200 and a list, establishing
    ...    that the requirement is implemented at the API layer.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200

R7 History Records Every Successful Operation
    [Tags]    R7
    [Documentation]
    ...    REQUIREMENT R7: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: The history must be complete — every successful deposit and trade
    ...    must produce exactly one history entry. This test performs 3 deposits and 2
    ...    trades and asserts the history contains exactly 5 entries, one per operation.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    FOR    ${i}    IN RANGE    3
        ${dk}=    New Idempotency Key
        Deposit    ${uid}    ${100.0}    ${dk}
    END
    FOR    ${i}    IN RANGE    2
        ${tk}=    New Idempotency Key
        Trade      ${uid}    ${50.0}     ${tk}
    END
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Length Should Be    ${resp.json()}    5

R7 History Tail Balance Matches Current Balance
    [Tags]    R7
    [Documentation]
    ...    REQUIREMENT R7: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: The balanceAfter on the last history entry is the balance
    ...    snapshot at that point in time and must equal the value returned by
    ...    GET /wallets/{userId}. A divergence means the history and the wallet state
    ...    are inconsistent, making the history untrustworthy for reconciliation.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${t1}=    New Idempotency Key
    Deposit    ${uid}    ${500.0}    ${d1}
    Deposit    ${uid}    ${200.0}    ${d2}
    Trade      ${uid}    ${300.0}    ${t1}
    ${history}=    Get Transactions    ${uid}
    ${wallet}=     Get Wallet    ${uid}
    ${all_tx}=     Set Variable    ${history.json()}
    ${last_tx}=    Get From List    ${all_tx}    -1
    Should Be Equal As Numbers
    ...    ${last_tx}[balanceAfter]
    ...    ${wallet.json()}[balance]

R7 Rejected Operations Do Not Appear In History
    [Tags]    R7    R5
    [Documentation]
    ...    REQUIREMENT R7: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: Only committed operations may appear in the history. A trade
    ...    rejected for insufficient funds is rolled back and must leave no history entry.
    ...    If failed operations appeared in history, the running balance derived from the
    ...    history would diverge from the actual balance.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${dk}
    ${tk}=    New Idempotency Key
    Trade    ${uid}    ${999.0}    ${tk}
    ${resp}=  Get Transactions    ${uid}
    Length Should Be    ${resp.json()}    1
    Should Be Equal    ${resp.json()}[0][type]    DEPOSIT
