*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
New User Onboarding - Wallet Created With Zero Balance
    [Documentation]
    ...    GIVEN a user has no wallet
    ...    WHEN the platform creates one for them
    ...    THEN the wallet exists with a zero balance and the user's ID

    ${uid}=    New User Id
    ${resp}=   Create Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    201
    Should Be Equal                ${resp.json()}[userId]     ${uid}
    Should Be Equal As Numbers     ${resp.json()}[balance]    0
    ${get}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${get.json()}[balance]    0

User Receives Initial Deposit And Can Verify Balance
    [Documentation]
    ...    GIVEN a wallet exists
    ...    WHEN a deposit of 100.00 is credited
    ...    THEN the balance reported by GET /wallets/{userId} is 100.00

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${dep}=    Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${dep.status_code}    200
    Should Be Equal As Numbers     ${dep.json()}[balanceAfter]    100.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Active Trader Executes A Full Session - Balance Tracks Every Move
    [Documentation]
    ...    GIVEN a funded wallet (500.00)
    ...    WHEN the user executes two trades (200.00, 150.00)
    ...    THEN each trade response reports the correct running balance
    ...    AND the final GET confirms 150.00 remaining

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${500.0}    ${dk}
    ${t1}=    New Idempotency Key
    ${r1}=    Trade    ${uid}    ${200.0}    ${t1}
    Should Be Equal As Numbers    ${r1.json()}[balanceAfter]    300.0
    ${t2}=    New Idempotency Key
    ${r2}=    Trade    ${uid}    ${150.0}    ${t2}
    Should Be Equal As Numbers    ${r2.json()}[balanceAfter]    150.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    150.0

User Tops Up Multiple Times Before Trading
    [Documentation]
    ...    GIVEN a user makes three separate deposits (100 + 250 + 50 = 400)
    ...    WHEN they execute two trades (200 + 100)
    ...    THEN the final balance is exactly 100.00

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${d3}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${d1}
    Deposit    ${uid}    ${250.0}    ${d2}
    Deposit    ${uid}    ${50.0}     ${d3}
    ${wallet_mid}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet_mid.json()}[balance]    400.0
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    Trade    ${uid}    ${200.0}    ${t1}
    Trade    ${uid}    ${100.0}    ${t2}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

User Exhausts Balance And Is Blocked From Further Trades
    [Documentation]
    ...    GIVEN a wallet with exactly 200.00
    ...    WHEN the user trades the entire balance
    ...    THEN the balance is 0.00
    ...    AND any subsequent trade — even for 0.01 — is rejected with 422

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${t1}=    New Idempotency Key
    Trade    ${uid}    ${200.0}    ${t1}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0
    ${tiny}=    Evaluate    0.01
    ${t2}=    New Idempotency Key
    ${resp}=  Trade    ${uid}    ${tiny}    ${t2}
    Should Be Equal As Integers    ${resp.status_code}    422

User Recovers From Insufficient Funds By Topping Up
    [Documentation]
    ...    GIVEN a trade fails because the balance is too low (422)
    ...    WHEN the user tops up and retries the exact same request
    ...    THEN the trade succeeds and the final balance is correct

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${80.0}    ${dk}
    ${trade_key}=    New Idempotency Key
    ${fail}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${fail.status_code}    422
    ${top_up_key}=    New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${top_up_key}
    ${ok}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${ok.status_code}    200
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    30.0

Two Users Have Completely Isolated Wallets
    [Documentation]
    ...    GIVEN User A and User B each have a wallet
    ...    WHEN A deposits and trades
    ...    THEN B's balance is unaffected in all intermediate and final states

    ${uid_a}=    New User Id
    ${uid_b}=    New User Id
    Create Wallet    ${uid_a}
    Create Wallet    ${uid_b}
    ${dkb}=    New Idempotency Key
    Deposit    ${uid_b}    ${100.0}    ${dkb}
    ${dka}=    New Idempotency Key
    Deposit    ${uid_a}    ${300.0}    ${dka}
    ${ta}=    New Idempotency Key
    Trade    ${uid_a}    ${150.0}    ${ta}
    ${wb_mid}=    Get Wallet    ${uid_b}
    Should Be Equal As Numbers    ${wb_mid.json()}[balance]    100.0
    ${wa}=    Get Wallet    ${uid_a}
    ${wb}=    Get Wallet    ${uid_b}
    Should Be Equal As Numbers    ${wa.json()}[balance]    150.0
    Should Be Equal As Numbers    ${wb.json()}[balance]    100.0

Retrying A Deposit Five Times Does Not Accumulate Balance
    [Documentation]
    ...    GIVEN a client that retries a deposit on every network hiccup
    ...    WHEN the same request is sent 5 times with the same Idempotency-Key
    ...    THEN all 5 calls return 200 and the balance is credited exactly once

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    FOR    ${i}    IN RANGE    5
        ${r}=    Deposit    ${uid}    ${50.0}    ${key}
        Should Be Equal As Integers    ${r.status_code}    200
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    50.0

Registering The Same Wallet Twice Is Idempotent At The HTTP Layer
    [Documentation]
    ...    GIVEN a wallet creation request is retried after a timeout
    ...    WHEN the same userId is submitted again
    ...    THEN the second call returns 409 (not 500) — the error is clean and predictable

    ${uid}=    New User Id
    ${r1}=    Create Wallet    ${uid}
    Should Be Equal As Integers    ${r1.status_code}    201
    ${r2}=    Create Wallet    ${uid}
    Should Be Equal As Integers    ${r2.status_code}    409
    Should Be Equal    ${r2.json()}[error]    Conflict
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0
