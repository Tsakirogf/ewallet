*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
Trade Returns 200 With Full Transaction Response
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${key}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    200
    ${body}=   Set Variable    ${resp.json()}
    Should Be Equal             ${body}[type]             TRADE
    Should Be Equal As Numbers  ${body}[amount]           100.0
    Should Be Equal As Numbers  ${body}[balanceAfter]     100.0
    Should Be Equal             ${body}[userId]           ${uid}
    Should Be Equal             ${body}[idempotencyKey]   ${key}

Trade Reduces Balance Correctly
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${dk}
    ${k1}=     New Idempotency Key
    ${k2}=     New Idempotency Key
    ${r1}=     Trade    ${uid}    ${100.0}    ${k1}
    Should Be Equal As Numbers    ${r1.json()}[balanceAfter]    200.0
    ${r2}=     Trade    ${uid}    ${50.0}     ${k2}
    Should Be Equal As Numbers    ${r2.json()}[balanceAfter]    150.0

Trade Entire Balance Returns 200 With Zero Balance
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${dk}
    ${key}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal As Numbers     ${resp.json()}[balanceAfter]    0.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0

Trade With Insufficient Funds Returns 422
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${dk}
    ${key}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    422
    Should Be Equal As Integers    ${resp.json()}[status]    422
    Should Be Equal                ${resp.json()}[error]     Unprocessable Entity

Trade Against Empty Wallet Returns 422
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${tiny}=   Evaluate    0.01
    ${resp}=   Trade    ${uid}    ${tiny}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    422

Trade To Nonexistent Wallet Returns 404
    ${uid}=    New User Id
    ${key}=    New Idempotency Key
    ${resp}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    404

Trade Idempotency Replay Returns 200 Balance Debited Once
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${key}=    New Idempotency Key
    ${r1}=     Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r1.status_code}    200
    ${r2}=     Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r2.status_code}    200
    Should Be Equal    ${r2.json()}[idempotencyKey]    ${key}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Failed Trade Does Not Consume The Idempotency Key
    [Documentation]    A key that produced 422 remains free to retry after a top-up.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk1}=    New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${dk1}
    ${trade_key}=    New Idempotency Key
    ${fail}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${fail.status_code}    422
    ${dk2}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${dk2}
    ${ok}=    Trade    ${uid}    ${100.0}    ${trade_key}
    Should Be Equal As Integers    ${ok.status_code}    200
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    50.0

Trade Idempotency Conflict Returns 409
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${500.0}    ${dk}
    ${key}=    New Idempotency Key
    Trade      ${uid}    ${100.0}    ${key}
    ${resp}=   Trade    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    409
