*** Settings ***
Resource    ../resources/common.resource

*** Test Cases ***
Unauthenticated Request Returns 401
    Create Session    anon    ${BASE_URL}    disable_warnings=True
    ${resp}=    GET On Session    anon    /wallets/any-user    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    401
    [Teardown]    Delete All Sessions

Wrong Password Returns 401
    ${bad}=    Create List    ${USERNAME}    wrongpassword
    Create Session    bad_pw    ${BASE_URL}    auth=${bad}    disable_warnings=True
    ${resp}=    GET On Session    bad_pw    /wallets/any-user    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    401
    [Teardown]    Delete All Sessions

Unknown Username Returns 401
    ${bad}=    Create List    nobody    ${PASSWORD}
    Create Session    bad_user    ${BASE_URL}    auth=${bad}    disable_warnings=True
    ${resp}=    GET On Session    bad_user    /wallets/any-user    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    401
    [Teardown]    Delete All Sessions

Unauthenticated Deposit Returns 401
    Create Session    anon2    ${BASE_URL}    disable_warnings=True
    ${body}=       Create Dictionary    amount=${100.0}
    ${headers}=    Create Dictionary    Idempotency-Key=some-key
    ${resp}=    POST On Session    anon2    /wallets/any-user/deposit
    ...    json=${body}    headers=${headers}    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    401
    [Teardown]    Delete All Sessions

Valid Credentials Allow Access
    ${auth}=    Create List    ${USERNAME}    ${PASSWORD}
    Create Session    valid    ${BASE_URL}    auth=${auth}    disable_warnings=True
    ${uid}=    New User Id
    POST On Session    valid    /wallets/${uid}    expected_status=any
    ${resp}=    GET On Session    valid    /wallets/${uid}    expected_status=any
    Should Be Equal As Integers    ${resp.status_code}    200
    [Teardown]    Delete All Sessions
