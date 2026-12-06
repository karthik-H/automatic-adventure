#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
CASE_SUFFIX="$(date +%s%N)_$$"
USER_NAME="WrongPass Target ${CASE_SUFFIX}"
USER_EMAIL="wrongpass_${CASE_SUFFIX}@example.com"
CORRECT_PASSWORD="CorrectPass123_${CASE_SUFFIX}"
WRONG_PASSWORD="WrongPass999_${CASE_SUFFIX}"

# Given
cv_step Given "register a user with a known email and password" $LINENO
cv_prereq "register target user" $LINENO
REG_PAYLOAD="$(jq -n \
  --arg name "$USER_NAME" \
  --arg email "$USER_EMAIL" \
  --arg password "$CORRECT_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

WRONG_LOGIN_PAYLOAD="$(jq -n \
  --arg email "$USER_EMAIL" \
  --arg password "$WRONG_PASSWORD" \
  '{email: $email, password: $password}')"

# When
cv_step When "client attempts to log in with the registered email and an incorrect password" $LINENO
cv_http POST /auth/login "$WRONG_LOGIN_PAYLOAD"
LOGIN_STATUS="$CV_HTTP_STATUS"
LOGIN_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify login is refused and no sign-in credentials or user details are returned" $LINENO
[ "$LOGIN_STATUS" = "401" ] || cv_fail "security violation: expected HTTP 401 for wrong password login got $LOGIN_STATUS: $LOGIN_BODY" $LINENO

RETURNED_TOKEN="$(printf '%s' "$LOGIN_BODY" | jq -r '.token // empty' 2>/dev/null || true)"
RETURNED_USER="$(printf '%s' "$LOGIN_BODY" | jq -r '.user // empty' 2>/dev/null || true)"

[ -z "$RETURNED_TOKEN" ] || cv_fail "security violation: login with wrong password returned a token" $LINENO
[ -z "$RETURNED_USER" ] || cv_fail "security violation: login with wrong password returned user object: $RETURNED_USER" $LINENO

# Cleanup
cv_step Cleanup "no deletable user endpoint exists; unique email isolates test user" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_8"
