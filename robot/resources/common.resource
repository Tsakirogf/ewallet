*** Settings ***
Library    RequestsLibrary
Library    Collections

*** Variables ***
${BASE_URL}     http://localhost:8080
${USERNAME}     user
${PASSWORD}     changeme

*** Keywords ***
Suite Setup
    ${auth}=    Create List    ${USERNAME}    ${PASSWORD}
    Create Session    ewallet    ${BASE_URL}    auth=${auth}    disable_warnings=True

Suite Teardown
    Delete All Sessions

New User Id
    ${id}=    Evaluate    'u-' + __import__('uuid').uuid4().hex[:10]
    RETURN    ${id}

New Idempotency Key
    ${key}=    Evaluate    __import__('uuid').uuid4().hex
    RETURN    ${key}

Create Wallet
    [Arguments]    ${user_id}
    ${resp}=    POST On Session    ewallet    /wallets/${user_id}    expected_status=any
    RETURN    ${resp}

Get Wallet
    [Arguments]    ${user_id}
    ${resp}=    GET On Session    ewallet    /wallets/${user_id}    expected_status=any
    RETURN    ${resp}

Deposit
    [Arguments]    ${user_id}    ${amount}    ${idem_key}
    ${body}=       Create Dictionary    amount=${amount}
    ${headers}=    Create Dictionary    Idempotency-Key=${idem_key}
    ${resp}=    POST On Session    ewallet    /wallets/${user_id}/deposit
    ...    json=${body}    headers=${headers}    expected_status=any
    RETURN    ${resp}

Trade
    [Arguments]    ${user_id}    ${amount}    ${idem_key}
    ${body}=       Create Dictionary    amount=${amount}
    ${headers}=    Create Dictionary    Idempotency-Key=${idem_key}
    ${resp}=    POST On Session    ewallet    /wallets/${user_id}/trade
    ...    json=${body}    headers=${headers}    expected_status=any
    RETURN    ${resp}

Get Transactions
    [Arguments]    ${user_id}
    ${resp}=    GET On Session    ewallet    /wallets/${user_id}/transactions    expected_status=any
    RETURN    ${resp}
