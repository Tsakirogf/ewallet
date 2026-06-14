*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
History Is Empty For A Wallet With No Operations
    [Tags]    REQ-HISTORY
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: A freshly created wallet has made no operations. The history
    ...    endpoint must return an empty list — not a 404 or an error — so callers can
    ...    always rely on a consistent response shape regardless of wallet age.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Empty    ${resp.json()}

History Returns 404 For A Nonexistent Wallet
    [Tags]    REQ-HISTORY
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: Requesting history for a wallet that does not exist must return
    ...    404, not an empty list. An empty list would mask the difference between "no
    ...    operations yet" and "this user has no wallet at all."
    ${uid}=    New User Id
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    404

Deposit Appears In History With Correct Fields
    [Tags]    REQ-HISTORY    REQ-DEPOSIT
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: After a successful deposit the history must contain exactly one
    ...    entry. Every field in the record (type, amount, balanceAfter, idempotencyKey,
    ...    createdAt, userId) must be populated and correct. A missing or wrong field
    ...    would break any downstream audit or reconciliation process.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Length Should Be    ${resp.json()}    1
    ${tx}=     Set Variable    ${resp.json()}[0]
    Should Be Equal             ${tx}[type]             DEPOSIT
    Should Be Equal As Numbers  ${tx}[amount]           100.0
    Should Be Equal As Numbers  ${tx}[balanceAfter]     100.0
    Should Be Equal             ${tx}[userId]           ${uid}
    Should Be Equal             ${tx}[idempotencyKey]   ${key}
    Should Not Be Empty         ${tx}[id]
    Should Not Be Empty         ${tx}[createdAt]

Trade Appears In History With Correct Fields
    [Tags]    REQ-HISTORY    REQ-TRADE
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: The same field-completeness guarantee must hold for TRADE records.
    ...    The balanceAfter must reflect the post-trade balance, giving auditors a running
    ...    balance snapshot at every point in time without replaying the entire log.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=     New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${dk}
    ${tk}=     New Idempotency Key
    Trade      ${uid}    ${75.0}     ${tk}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Length Should Be    ${resp.json()}    2
    ${trade_tx}=    Set Variable    ${resp.json()}[1]
    Should Be Equal             ${trade_tx}[type]           TRADE
    Should Be Equal As Numbers  ${trade_tx}[amount]         75.0
    Should Be Equal As Numbers  ${trade_tx}[balanceAfter]   125.0
    Should Be Equal             ${trade_tx}[userId]         ${uid}

History Is In Chronological Order
    [Tags]    REQ-HISTORY
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: Audit logs are only useful if they are ordered chronologically.
    ...    This test performs a known sequence of operations and verifies that the returned
    ...    list reflects the same order — oldest first — so the running balance in each
    ...    entry forms a coherent chain.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${t1}=    New Idempotency Key
    Deposit    ${uid}    ${300.0}    ${d1}
    Deposit    ${uid}    ${200.0}    ${d2}
    Trade      ${uid}    ${100.0}    ${t1}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Length Should Be    ${resp.json()}    3
    Should Be Equal    ${resp.json()}[0][type]    DEPOSIT
    Should Be Equal    ${resp.json()}[1][type]    DEPOSIT
    Should Be Equal    ${resp.json()}[2][type]    TRADE
    Should Be Equal As Numbers    ${resp.json()}[0][balanceAfter]    300.0
    Should Be Equal As Numbers    ${resp.json()}[1][balanceAfter]    500.0
    Should Be Equal As Numbers    ${resp.json()}[2][balanceAfter]    400.0

History Is Scoped To The Wallet Owner
    [Tags]    REQ-HISTORY
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: Each wallet's history must contain only that user's operations.
    ...    Leaking another user's transactions is both a correctness failure and a privacy
    ...    violation. This test runs operations for two users and confirms the histories
    ...    are completely independent.
    ${uid_a}=    New User Id
    ${uid_b}=    New User Id
    Create Wallet    ${uid_a}
    Create Wallet    ${uid_b}
    ${da}=    New Idempotency Key
    ${db}=    New Idempotency Key
    Deposit    ${uid_a}    ${500.0}    ${da}
    Deposit    ${uid_b}    ${999.0}    ${db}
    ${resp_a}=    Get Transactions    ${uid_a}
    ${resp_b}=    Get Transactions    ${uid_b}
    Length Should Be    ${resp_a.json()}    1
    Length Should Be    ${resp_b.json()}    1
    Should Be Equal As Numbers    ${resp_a.json()}[0][amount]    500.0
    Should Be Equal As Numbers    ${resp_b.json()}[0][amount]    999.0

Rejected Trade Does Not Appear In History
    [Tags]    REQ-HISTORY    REQ-NO-OVERDRAFT
    [Documentation]
    ...    REQUIREMENT: "A trade must not be allowed if it would take the balance negative."
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: A rejected trade (422 Insufficient Funds) is never applied to
    ...    the wallet, so it must not appear in the history. Recording a failed operation
    ...    would corrupt the audit trail and confuse clients that iterate history to
    ...    reconstruct the balance.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${dk}=    New Idempotency Key
    Deposit    ${uid}    ${50.0}    ${dk}
    ${tk}=    New Idempotency Key
    ${fail}=  Trade    ${uid}    ${100.0}    ${tk}
    Should Be Equal As Integers    ${fail.status_code}    422
    ${resp}=  Get Transactions    ${uid}
    Length Should Be    ${resp.json()}    1
    Should Be Equal    ${resp.json()}[0][type]    DEPOSIT

Idempotency Replay Does Not Produce A Duplicate History Entry
    [Tags]    REQ-HISTORY    REQ-IDEMPOTENCY
    [Documentation]
    ...    REQUIREMENT: "Retried requests must not be applied twice."
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: Replaying a deposit with the same Idempotency-Key must not
    ...    create a second entry in the history. If a replay added a record, the history
    ...    count would grow with each retry, the balance reconstruction from history
    ...    would diverge from the actual balance, and auditors would see phantom operations.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${key}=    New Idempotency Key
    Deposit    ${uid}    ${100.0}    ${key}
    Deposit    ${uid}    ${100.0}    ${key}
    Deposit    ${uid}    ${100.0}    ${key}
    ${resp}=   Get Transactions    ${uid}
    Length Should Be    ${resp.json()}    1
    Should Be Equal As Numbers    ${resp.json()}[0][amount]    100.0

History BalanceAfter Chain Matches Current Balance
    [Tags]    REQ-HISTORY    REQ-BALANCE
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: The balanceAfter of the last entry in the history must equal
    ...    the current balance returned by GET /wallets/{userId}. If these diverge, the
    ...    history is internally inconsistent and cannot be used for reconciliation.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    Deposit    ${uid}    ${400.0}    ${d1}
    Deposit    ${uid}    ${100.0}    ${d2}
    Trade      ${uid}    ${150.0}    ${t1}
    Trade      ${uid}    ${75.0}     ${t2}
    ${history}=    Get Transactions    ${uid}
    ${wallet}=     Get Wallet    ${uid}
    ${all_tx}=     Set Variable    ${history.json()}
    ${last_tx}=    Get From List    ${all_tx}    -1
    Should Be Equal As Numbers
    ...    ${last_tx}[balanceAfter]
    ...    ${wallet.json()}[balance]

Full Operation Mix Produces Complete And Correct History
    [Tags]    REQ-HISTORY    REQ-DEPOSIT    REQ-TRADE
    [Documentation]
    ...    REQUIREMENT: "We need to be able to see the history of operations on a wallet."
    ...    JUSTIFICATION: An end-to-end scenario with 3 deposits and 2 trades confirms
    ...    that every operation is recorded, the type sequence is correct, and the
    ...    running balanceAfter chain reconstructs the final balance. This is the
    ...    primary acceptance test for the audit trail requirement.
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${d1}=    New Idempotency Key
    ${d2}=    New Idempotency Key
    ${d3}=    New Idempotency Key
    ${t1}=    New Idempotency Key
    ${t2}=    New Idempotency Key
    Deposit    ${uid}    ${200.0}    ${d1}
    Deposit    ${uid}    ${300.0}    ${d2}
    Trade      ${uid}    ${100.0}    ${t1}
    Deposit    ${uid}    ${50.0}     ${d3}
    Trade      ${uid}    ${75.0}     ${t2}
    ${resp}=   Get Transactions    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Length Should Be    ${resp.json()}    5
    Should Be Equal    ${resp.json()}[0][type]    DEPOSIT
    Should Be Equal    ${resp.json()}[1][type]    DEPOSIT
    Should Be Equal    ${resp.json()}[2][type]    TRADE
    Should Be Equal    ${resp.json()}[3][type]    DEPOSIT
    Should Be Equal    ${resp.json()}[4][type]    TRADE
    # 200+300-100+50-75 = 375
    Should Be Equal As Numbers    ${resp.json()}[4][balanceAfter]    375.0
    ${wallet}=    Get Wallet    ${uid}
    Should Be Equal As Numbers    ${wallet.json()}[balance]    375.0
