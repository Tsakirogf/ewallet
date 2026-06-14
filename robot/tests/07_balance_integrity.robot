*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
Balance Equals Sum Of Deposits Minus Sum Of Trades
    [Documentation]
    ...    GIVEN a wallet receives N deposits and M trades with known amounts
    ...    THEN balance = Σdeposits − Σtrades regardless of interleaving order
    ...    Deposits: 200 + 150 + 100 + 50 = 500
    ...    Trades:   120 + 80 + 75        = 275
    ...    Expected: 500 - 275            = 225

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${d3}=    New Idempotency Key
    ${d4}=    New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${d1}
    Deposit    ${uid}    ${150.0}    ${d2}
    Deposit    ${uid}    ${100.0}    ${d3}
    Deposit    ${uid}    ${50.0}     ${d4}
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    ${t3}=    New Idempotency Key
    Trade    ${uid}    ${120.0}    ${t1}
    Trade    ${uid}    ${80.0}     ${t2}
    Trade    ${uid}    ${75.0}     ${t3}
    ${wallet}=    Get Wallet    ${uid}
    ${expected}=    Evaluate    200 + 150 + 100 + 50 - 120 - 80 - 75
    Should Be Equal As Numbers    ${wallet.json()}[balance]    ${expected}

Fractional Amounts Are Handled Without Rounding Error
    [Documentation]
    ...    GIVEN deposits and trades use cent-precision amounts
    ...    THEN the arithmetic is exact — no floating-point drift
    ...    Scenario: deposit 99.99, trade 33.33 × 3 = 99.99, final balance 0.00

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${99.99}    ${dk}
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    ${t3}=    New Idempotency Key
    ${amt}=    Evaluate    33.33
    Trade    ${uid}    ${amt}    ${t1}
    Trade    ${uid}    ${amt}    ${t2}
    Trade    ${uid}    ${amt}    ${t3}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0

Balance Is Never Negative After A Rejected Trade
    [Documentation]
    ...    GIVEN balance is 50.00
    ...    WHEN a trade for 100.00 is rejected (422)
    ...    THEN the balance remains exactly 50.00 — the rejection is clean with no side effects

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${dk}
    ${t1}=    New Idempotency Key
    ${resp}=  Trade    ${uid}    ${100.0}    ${t1}
    Should Be Equal As Integers    ${resp.status_code}    422
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    50.0

Sequential Trades Drain Balance To Zero Exactly
    [Documentation]
    ...    GIVEN balance is exactly N × trade_amount
    ...    WHEN N trades are executed in sequence
    ...    THEN balance reaches 0.00 — never overshoots or goes negative

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${dk}
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    ${t3}=    New Idempotency Key
    Trade    ${uid}    ${100.0}    ${t1}
    Trade    ${uid}    ${100.0}    ${t2}
    Trade    ${uid}    ${100.0}    ${t3}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0
    ${t4}=    New Idempotency Key
    ${over}=  Trade    ${uid}    ${0.01}    ${t4}
    Should Be Equal As Integers    ${over.status_code}    422

Each Trade Response Reports Correct Running Balance
    [Documentation]
    ...    GIVEN a funded wallet
    ...    THEN the balanceAfter field in every trade response is consistent
    ...    with incrementally subtracting from the previous value

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${1000.0}    ${dk}
    ${amounts}=    Create List    ${100.0}    ${200.0}    ${50.0}    ${300.0}
    ${running}=    Set Variable    ${1000.0}
    FOR    ${amt}    IN    @{amounts}
        ${key}=     New Idempotency Key
        ${resp}=    Trade    ${uid}    ${amt}    ${key}
        Should Be Equal As Integers    ${resp.status_code}    200
        ${running}=    Evaluate    ${running} - ${amt}
        Should Be Equal As Numbers    ${resp.json()}[balanceAfter]    ${running}
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    ${running}

Rejected Trade Leaves Idempotency Key Available For Retry
    [Documentation]
    ...    GIVEN a trade is rejected with 422 (insufficient funds)
    ...    THEN the idempotency key is not recorded in the system
    ...    AND the same key can be reused after the wallet is topped up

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
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    40.0

Large Deposit Followed By Many Small Trades Stays Consistent
    [Documentation]
    ...    GIVEN a deposit of 1000.00
    ...    WHEN 10 trades of 75.00 each are executed (total 750.00)
    ...    THEN the final balance is exactly 250.00

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${1000.0}    ${dk}
    FOR    ${i}    IN RANGE    10
        ${key}=    New Idempotency Key
        ${resp}=   Trade    ${uid}    ${75.0}    ${key}
        Should Be Equal As Integers    ${resp.status_code}    200
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    250.0
