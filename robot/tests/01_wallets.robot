*** Settings ***
Resource        ../resources/common.resource
Suite Setup     Suite Setup
Suite Teardown  Suite Teardown

*** Test Cases ***
Create Wallet Returns 201 With Zero Balance
    ${uid}=    New User Id
    ${resp}=   Create Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    201
    Should Be Equal                ${resp.json()}[userId]     ${uid}
    Should Be Equal As Numbers     ${resp.json()}[balance]    0

Create Duplicate Wallet Returns 409
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${resp}=   Create Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    409
    Should Be Equal As Integers    ${resp.json()}[status]    409
    Should Be Equal                ${resp.json()}[error]     Conflict

Get Existing Wallet Returns 200
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${resp}=   Get Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    200
    Should Be Equal                ${resp.json()}[userId]     ${uid}
    Should Be Equal As Numbers     ${resp.json()}[balance]    0

Get Nonexistent Wallet Returns 404
    ${uid}=    New User Id
    ${resp}=   Get Wallet    ${uid}
    Should Be Equal As Integers    ${resp.status_code}    404
    Should Be Equal As Integers    ${resp.json()}[status]    404
    Should Be Equal                ${resp.json()}[error]     Not Found

Get Wallet Balance Reflects Deposits
    ${uid}=    New User Id
    Create Wallet    ${uid}
    ${k1}=    New Idempotency Key
    ${k2}=    New Idempotency Key
    Deposit    ${uid}    ${150.0}    ${k1}
    Deposit    ${uid}    ${75.0}     ${k2}
    ${resp}=   Get Wallet    ${uid}
    Should Be Equal As Numbers    ${resp.json()}[balance]    225.0
