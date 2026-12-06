#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
CASE_SUFFIX="$(date +%s%N)_$$"
VISITOR_NAME="Visitor ${CASE_SUFFIX}"
VISITOR_EMAIL="visitor_${CASE_SUFFIX}@example.com"
VISITOR_PASSWORD="Password123_${CASE_SUFFIX}"

# Given
cv_step Given "prepare unauthenticated visitor registration payload" $LINENO
REG_PAYLOAD="$(jq -n \
  --arg name "$VISITOR_NAME" \
  --arg email "$VISITOR_EMAIL" \
  --arg password "$VISITOR_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"

# When
cv_step When "unauthenticated visitor registers with name, email and password" $LINENO
cv_http POST /auth/register "$REG_PAYLOAD"
REG_STATUS="$CV_HTTP_STATUS"
REG_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify customer account is created and can log in with same credentials" $LINENO
[ "$REG_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /auth/register got $REG_STATUS: $REG_BODY" $LINENO

REG_TOKEN="$(printf '%s' "$REG_BODY" | jq -r '.token // empty')"
REG_USER_ID="$(printf '%s' "$REG_BODY" | jq -r '.user.id // empty')"
REG_USER_NAME="$(printf '%s' "$REG_BODY" | jq -r '.user.name // empty')"
REG_USER_EMAIL="$(printf '%s' "$REG_BODY" | jq -r '.user.email // empty')"
REG_USER_ROLE="$(printf '%s' "$REG_BODY" | jq -r '.user.role // empty')"
REG_HAS_HASH="$(printf '%s' "$REG_BODY" | jq -r 'has("passwordHash") or (.user | has("passwordHash"))')"

[ -n "$REG_TOKEN" ] || cv_fail "expected non-empty token from registration, got empty" $LINENO
[ -n "$REG_USER_ID" ] || cv_fail "expected user.id from registration, got empty" $LINENO
[ "$REG_USER_NAME" = "$VISITOR_NAME" ] || cv_fail "expected user.name '$VISITOR_NAME' got '$REG_USER_NAME'" $LINENO
[ "$REG_USER_EMAIL" = "$VISITOR_EMAIL" ] || cv_fail "expected user.email '$VISITOR_EMAIL' got '$REG_USER_EMAIL'" $LINENO
[ "$REG_USER_ROLE" = "CUSTOMER" ] || cv_fail "expected user.role 'CUSTOMER' got '$REG_USER_ROLE'" $LINENO
[ "$REG_HAS_HASH" = "false" ] || cv_fail "expected passwordHash not to be exposed in registration response" $LINENO

LOGIN_PAYLOAD="$(jq -n \
  --arg email "$VISITOR_EMAIL" \
  --arg password "$VISITOR_PASSWORD" \
  '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
LOGIN_STATUS="$CV_HTTP_STATUS"
LOGIN_BODY="$CV_HTTP_BODY"

[ "$LOGIN_STATUS" = "200" ] || cv_fail "expected HTTP 200 from POST /auth/login got $LOGIN_STATUS: $LOGIN_BODY" $LINENO

LOGIN_TOKEN="$(printf '%s' "$LOGIN_BODY" | jq -r '.token // empty')"
LOGIN_USER_ID="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.id // empty')"
LOGIN_USER_EMAIL="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.email // empty')"
LOGIN_USER_ROLE="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.role // empty')"

[ -n "$LOGIN_TOKEN" ] || cv_fail "expected non-empty token from login, got empty" $LINENO
[ "$LOGIN_USER_ID" = "$REG_USER_ID" ] || cv_fail "expected login user.id '$REG_USER_ID' got '$LOGIN_USER_ID'" $LINENO
[ "$LOGIN_USER_EMAIL" = "$VISITOR_EMAIL" ] || cv_fail "expected login user.email '$VISITOR_EMAIL' got '$LOGIN_USER_EMAIL'" $LINENO
[ "$LOGIN_USER_ROLE" = "CUSTOMER" ] || cv_fail "expected login user.role 'CUSTOMER' got '$LOGIN_USER_ROLE'" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${LOGIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 on GET /products with login token got $CV_HTTP_STATUS" $LINENO

# Cleanup
cv_step Cleanup "no deletable user endpoint exists; unique email isolates test user" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_1"
