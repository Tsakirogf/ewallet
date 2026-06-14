*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
Replayed Deposit Returns The Same Transaction Record
    [Documentation]
    ...    GIVEN a deposit has been processed
    ...    WHEN the exact same request is replayed
    ...    THEN the server returns the same transaction ID, type, amount, and idempotency key
    ...    AND the balance does not increase on replay

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${r1}=     Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r1.status_code}    200
    ${r2}=     Deposit    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${r2.status_code}    200
    Should Be Equal    ${r1.json()}[id]              ${r2.json()}[id]
    Should Be Equal    ${r1.json()}[type]            ${r2.json()}[type]
    Should Be Equal    ${r1.json()}[idempotencyKey]  ${r2.json()}[idempotencyKey]
    Should Be Equal As Numbers    ${r1.json()}[amount]        ${r2.json()}[amount]
    Should Be Equal As Numbers    ${r1.json()}[balanceAfter]  ${r2.json()}[balanceAfter]
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Replayed Trade Returns The Same Transaction Record
    [Documentation]
    ...    Same guarantee as deposits — a replayed trade returns the stored record unchanged.

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${key}=    New Idempotency Key
    ${r1}=     Trade    ${uid}    ${80.0}    ${key}
    ${r2}=     Trade    ${uid}    ${80.0}    ${key}
    Should Be Equal As Integers    ${r2.status_code}    200
    Should Be Equal    ${r1.json()}[id]              ${r2.json()}[id]
    Should Be Equal As Numbers    ${r1.json()}[balanceAfter]  ${r2.json()}[balanceAfter]
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    120.0

Different Keys For The Same Payload Are Independent Operations
    [Documentation]
    ...    GIVEN a client sends two deposits for the same amount but with different keys
    ...    THEN both are processed and the balance reflects both credits
    ...    (keys are unique → no idempotency match → two distinct transactions)

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${k1}=    New Idempotency Key
    ${k2}=    New Idempotency Key
    ${r1}=    Deposit    ${uid}    ${100.0}    ${k1}
    ${r2}=    Deposit    ${uid}    ${100.0}    ${k2}
    Should Be Equal As Integers    ${r1.status_code}    200
    Should Be Equal As Integers    ${r2.status_code}    200
    Should Not Be Equal    ${r1.json()}[id]    ${r2.json()}[id]
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    200.0

Changing Amount With The Same Key Is Rejected As A Conflict
    [Documentation]
    ...    GIVEN a deposit has been processed with key K and amount 100
    ...    WHEN the client retries with key K but amount 200
    ...    THEN the server returns 409 Conflict to signal a payload mismatch

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    ${resp}=   Deposit    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${resp.status_code}    409
    Should Be Equal    ${resp.json()}[error]    Conflict
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Idempotency Key Is Scoped To The User — Same Key For Different Users Is Allowed
    [Documentation]
    ...    GIVEN User A and User B each use the same idempotency key K
    ...    THEN both requests are processed independently
    ...    AND neither deposit is blocked or confused with the other

    ${uid_a}=    New User Id
    ${uid_b}=    New User Id
    Create Wallet    ${uid_a}
    Create Wallet    ${uid_b}
    ${shared_key}=    New Idempotency Key
    ${ra}=    Deposit    ${uid_a}    ${100.0}    ${shared_key}
    ${rb}=    Deposit    ${uid_b}    ${250.0}    ${shared_key}
    Should Be Equal As Integers    ${ra.status_code}    200
    Should Be Equal As Integers    ${rb.status_code}    200
    Should Not Be Equal    ${ra.json()}[id]    ${rb.json()}[id]
    ${wa}=    Get Wallet    ${uid_a}
    ${wb}=    Get Wallet    ${uid_b}
    Should Be Equal As Numbers    ${wa.json()}[balance]    100.0
    Should Be Equal As Numbers    ${wb.json()}[balance]    250.0

Operation Type Is Part Of The Idempotency Scope
    [Documentation]
    ...    GIVEN the same key K is used for a DEPOSIT and then a TRADE
    ...    THEN both succeed — the type is part of the hash so there is no key collision

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    ${dep}=    Deposit    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${dep.status_code}    200
    ${trade}=  Trade    ${uid}    ${200.0}    ${key}
    Should Be Equal As Integers    ${trade.status_code}    200
    Should Not Be Equal    ${dep.json()}[id]      ${trade.json()}[id]
    Should Be Equal        ${dep.json()}[type]    DEPOSIT
    Should Be Equal        ${trade.json()}[type]  TRADE
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    0.0

Conflict Response Does Not Alter The Balance
    [Documentation]
    ...    GIVEN a conflict (409) is returned for a mismatched deposit retry
    ...    THEN the balance reflects only the original amount — not the conflicting one

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    Deposit    ${uid}    ${999.0}    ${key}
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    100.0

Multiple Replays Of A Trade All Return The Stored Result
    [Documentation]
    ...    GIVEN a trade has been processed
    ...    WHEN the client replays it three more times
    ...    THEN all replies have status 200, the same transaction ID, and balance is debited only once

    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${dk}
    ${key}=    New Idempotency Key
    ${orig}=   Trade    ${uid}    ${100.0}    ${key}
    Should Be Equal As Integers    ${orig.status_code}    200
    ${orig_id}=    Set Variable    ${orig.json()}[id]
    FOR    ${i}    IN RANGE    3
        ${replay}=    Trade    ${uid}    ${100.0}    ${key}
        Should Be Equal As Integers    ${replay.status_code}    200
        Should Be Equal    ${replay.json()}[id]    ${orig_id}
    END
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    200.0
