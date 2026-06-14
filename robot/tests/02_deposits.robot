*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
Deposit Returns 200 With Full Transaction Response
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${resp}=   Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    200
    ${body}=   Set Variable    ${resp.json()}
    Should Be Equal             ${body}[type]             DEPOSIT
    Should Be Equal As Numbers  ${body}[amount]           100.0
    Should Be Equal As Numbers  ${body}[balanceAfter]     100.0
    Should Be Equal             ${body}[userId]           ${uid}
    Should Be Equal             ${body}[idempotencyKey]   ${key}
    Should Not Be Empty         ${body}[id]

Deposit Accumulates Balance Correctly
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${k1}=    New Idempotency Key
    ${k2}=    New Idempotency Key
    ${r1}=    Deposit    ${uid}    ${100.0}    ${k1}
    Should Be Equal As Numbers    ${r1.json()}[balanceAfter]    100.0
    ${r2}=    Deposit    ${uid}    ${50.0}     ${k2}
    Should Be Equal As Numbers    ${r2.json()}[balanceAfter]    150.0

Deposit Without Idempotency Key Header Returns 400
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${body}=    Create Dictionary    amount=${100.0}
    ${resp}=    POST On Session    ewallet    /wallets/${uid}/deposit
    ...    json=${body}    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    400
    Should Contain    ${resp.json()}[message]    Idempotency-Key

Deposit With Negative Amount Returns 400
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=       New Idempotency Key
    ${neg}=       Evaluate    -50.0
    ${resp}=      Deposit    ${uid}    ${neg}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    400
    Should Be Equal                ${resp.json()}[error]    Bad Request

Deposit With Zero Amount Returns 400
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${zero}=   Evaluate    0
    ${resp}=   Deposit    ${uid}    ${zero}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    400

Deposit To Nonexistent Wallet Returns 404
    ${uid}=    New User Id
    ${key}=    New Idempotency Key
    ${resp}=   Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    404

Idempotency Replay Returns 200 And Balance Is Credited Once
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${r1}=     Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r1.status_code}    200
    ${r2}=     Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r2.status_code}    200
    Should Be Equal    ${r2.json()}[idempotencyKey]    ${key}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Idempotency Conflict Returns 409
    [Documentation]    Same key, different amount — server must reject it.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    ${resp}=   Deposit    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    409
    Should Be Equal As Integers    ${resp.json()}[status]    409

Idempotency Key Is User Scoped
    [Documentation]    Same key used by two different users must produce two independent transactions.
    ${uid_a}=    New User Id
    ${uid_b}=    New User Id
    Create Wallet    ${uid_a}
    Create Wallet    ${uid_b}
    ${key}=    New Idempotency Key
    ${ra}=    Deposit    ${uid_a}    ${100.0}    ${key}
    ${rb}=    Deposit    ${uid_b}    ${200.0}    ${key}
    Should Be Equal As Integers    ${ra.status_code}    200
    Should Be Equal As Integers    ${rb.status_code}    200
    ${wa}=    Get Wallet    ${uid_a}
    ${wb}=    Get Wallet    ${uid_b}
    Should Be Equal As Numbers    ${wa.json()}[balance]    100.0
    Should Be Equal As Numbers    ${wb.json()}[balance]    200.0
