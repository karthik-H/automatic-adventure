#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
CASE_SUFFIX="$(date +%s%N)_$$"
USER_NAME="Login User ${CASE_SUFFIX}"
USER_EMAIL="login_${CASE_SUFFIX}@example.com"
USER_PASSWORD="LoginPass123_${CASE_SUFFIX}"

# Given
cv_step Given "register a user who will log in without existing credentials" $LINENO
cv_prereq "register test user" $LINENO
REG_PAYLOAD="$(jq -n \
  --arg name "$USER_NAME" \
  --arg email "$USER_EMAIL" \
  --arg password "$USER_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite user registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$USER_ID" ] || cv_fail "prerequisite registration did not return user.id" $LINENO

LOGIN_PAYLOAD="$(jq -n \
  --arg email "$USER_EMAIL" \
  --arg password "$USER_PASSWORD" \
  '{email: $email, password: $password}')"

# When
cv_step When "registered user logs in with correct email and password without being signed in" $LINENO
cv_http POST /auth/login "$LOGIN_PAYLOAD"
LOGIN_STATUS="$CV_HTTP_STATUS"
LOGIN_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify sign-in credentials are returned and accepted on authenticated endpoints" $LINENO
[ "$LOGIN_STATUS" = "200" ] || cv_fail "expected HTTP 200 from POST /auth/login got $LOGIN_STATUS: $LOGIN_BODY" $LINENO

LOGIN_TOKEN="$(printf '%s' "$LOGIN_BODY" | jq -r '.token // empty')"
LOGIN_USER_ID="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.id // empty')"
LOGIN_USER_NAME="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.name // empty')"
LOGIN_USER_EMAIL="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.email // empty')"
LOGIN_USER_ROLE="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.role // empty')"

[ -n "$LOGIN_TOKEN" ] || cv_fail "expected non-empty token from POST /auth/login, got empty" $LINENO
[ "$LOGIN_USER_ID" = "$USER_ID" ] || cv_fail "expected user.id '$USER_ID' got '$LOGIN_USER_ID'" $LINENO
[ "$LOGIN_USER_NAME" = "$USER_NAME" ] || cv_fail "expected user.name '$USER_NAME' got '$LOGIN_USER_NAME'" $LINENO
[ "$LOGIN_USER_EMAIL" = "$USER_EMAIL" ] || cv_fail "expected user.email '$USER_EMAIL' got '$LOGIN_USER_EMAIL'" $LINENO
[ "$LOGIN_USER_ROLE" = "CUSTOMER" ] || cv_fail "expected user.role 'CUSTOMER' got '$LOGIN_USER_ROLE'" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${LOGIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products using login token got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCTS_IS_ARRAY="$(printf '%s' "$CV_HTTP_BODY" | jq -r 'type == "array"')"
[ "$PRODUCTS_IS_ARRAY" = "true" ] || cv_fail "expected JSON array from GET /products got: $CV_HTTP_BODY" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${LOGIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases using login token got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASES_IS_ARRAY="$(printf '%s' "$CV_HTTP_BODY" | jq -r 'type == "array"')"
[ "$PURCHASES_IS_ARRAY" = "true" ] || cv_fail "expected JSON array from GET /purchases got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "no deletable user endpoint exists; unique email isolates test user" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_3"
