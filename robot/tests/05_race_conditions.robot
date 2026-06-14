*** Settings ***
Resource        ../resources/common.resource
Library         ../libraries/ConcurrentLibrary.py
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Variables ***
${THREADS}    5

*** Test Cases ***
Concurrent Deposits Same Key Credits Balance Exactly Once
    [Documentation]
    ...    5 threads fire the same deposit simultaneously. The DB unique constraint on
    ...    idempotency_key ensures only one write lands; the rest become replays.
    ...    Balance must equal one deposit amount, not five.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${responses}=    Fire Concurrent Deposits
    ...    ${BASE_URL}    ${uid}    ${100.0}    ${key}    ${USERNAME}    ${PASSWORD}    ${THREADS}
    ${ok}=    Count Responses With Status    ${responses}    200
    Should Be Equal As Integers    ${ok}    ${THREADS}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Concurrent Trades Partial Fulfillment Exactly N Succeed
    [Documentation]
    ...    Wallet funded for exactly 2 out of 5 trades (balance=200, trade=100).
    ...    The pessimistic lock serialises the threads so exactly 2 succeed (200)
    ...    and 3 are rejected (422). The final balance is 0 — never negative.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${responses}=    Fire Concurrent Trades
    ...    ${BASE_URL}    ${uid}    ${100.0}    ${USERNAME}    ${PASSWORD}    ${THREADS}
    ${ok}=      Count Responses With Status    ${responses}    200
    ${failed}=  Count Responses With Status    ${responses}    422
    Should Be Equal As Integers    ${ok}       2
    Should Be Equal As Integers    ${failed}   3
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0

Concurrent Wallet Creation Same User Only One Persists
    [Documentation]
    ...    5 threads race to create the same wallet. The primary-key constraint allows
    ...    exactly one INSERT; the rest receive 409.
    ${uid}=    New User Id
    ${responses}=    Fire Concurrent Wallet Creations
    ...    ${BASE_URL}    ${uid}    ${USERNAME}    ${PASSWORD}    ${THREADS}
    ${created}=    Count Responses With Status    ${responses}    201
    ${conflict}=   Count Responses With Status    ${responses}    409
    Should Be Equal As Integers    ${created}    1
    Should Be Equal As Integers    ${conflict}   4
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Integers    ${wallet.status_code}    200

Concurrent Deposits And Trades Exact Accounting Holds
    [Documentation]
    ...    3 sequential deposits (total 300) followed by 5 concurrent trades of 110 each.
    ...    Only 2 trades can succeed (2×110=220 ≤ 300; 3×110=330 > 300).
    ...    Final balance must be exactly 80 (300 − 220).
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${d3}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${d1}
    Deposit    ${uid}    ${100.0}    ${d2}
    Deposit    ${uid}    ${100.0}    ${d3}
    ${responses}=    Fire Concurrent Trades
    ...    ${BASE_URL}    ${uid}    ${110.0}    ${USERNAME}    ${PASSWORD}    ${THREADS}
    ${ok}=      Count Responses With Status    ${responses}    200
    ${failed}=  Count Responses With Status    ${responses}    422
    Should Be Equal As Integers    ${ok}       2
    Should Be Equal As Integers    ${failed}   3
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    80.0

Same Idempotency Key Across Different Operation Types Does Not Conflict
    [Documentation]
    ...    The hash includes the operation type, so a key used for DEPOSIT cannot
    ...    be silently re-used as a TRADE key — they hash differently and are
    ...    stored as independent transactions.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${dep}=    Deposit    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${dep.status_code}    200
    ${trade}=  Trade    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${trade.status_code}    200
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0

Concurrent Deposits Unique Keys All Land And Balance Is Sum Of All
    [Documentation]
    ...    5 threads each deposit 100 with their own unique idempotency key.
    ...    Every request must succeed (no key collision) and the final balance
    ...    must be 5 × 100 = 500 — no deposit is lost or duplicated.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${keys}=    Create List
    FOR    ${i}    IN RANGE    ${THREADS}
        ${k}=    New Idempotency Key
        Append To List    ${keys}    ${k}
    END
    ${responses}=    Fire Concurrent Deposits With Unique Keys
    ...    ${BASE_URL}    ${uid}    ${100.0}    ${keys}    ${USERNAME}    ${PASSWORD}
    ${ok}=    Count Responses With Status    ${responses}    200
    Should Be Equal As Integers    ${ok}    ${THREADS}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    500.0

Concurrent Wallet Creations For Different Users All Succeed
    [Documentation]
    ...    5 threads each create a wallet for a different user simultaneously.
    ...    There is no shared state between them, so all 5 must return 201.
    ${uids}=    Create List
    FOR    ${i}    IN RANGE    ${THREADS}
        ${uid}=    New User Id
        Append To List    ${uids}    ${uid}
    END
    ${responses}=    Fire Concurrent Wallet Creations For Unique Users
    ...    ${BASE_URL}    ${uids}    ${USERNAME}    ${PASSWORD}
    ${ok}=    Count Responses With Status    ${responses}    201
    Should Be Equal As Integers    ${ok}    ${THREADS}

Balance Never Goes Negative Under Maximum Concurrency
    [Documentation]
    ...    Wallet funded for exactly 1 trade. 10 threads race to spend it.
    ...    The pessimistic lock guarantees exactly 1 succeeds and balance ends at 0.
    ...    DB CHECK (balance >= 0) acts as a hard safety net if the lock ever fails.
    ${MANY}=    Set Variable    ${10}
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${dk}
    ${responses}=    Fire Concurrent Trades
    ...    ${BASE_URL}    ${uid}    ${100.0}    ${USERNAME}    ${PASSWORD}    ${MANY}
    ${ok}=    Count Responses With Status    ${responses}    200
    Should Be Equal As Integers    ${ok}    1
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0
