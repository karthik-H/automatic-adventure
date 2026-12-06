#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
CASE_SUFFIX="$(date +%s%N)_$$"
ORIG_NAME="Original User ${CASE_SUFFIX}"
ORIG_EMAIL="dup_${CASE_SUFFIX}@example.com"
ORIG_PASSWORD="OrigPassword123_${CASE_SUFFIX}"
OTHER_NAME="Second Visitor ${CASE_SUFFIX}"
OTHER_PASSWORD="OtherPassword456_${CASE_SUFFIX}"

# Given
cv_step Given "register an existing user with a unique email address" $LINENO
cv_prereq "register original user" $LINENO
ORIG_PAYLOAD="$(jq -n \
  --arg name "$ORIG_NAME" \
  --arg email "$ORIG_EMAIL" \
  --arg password "$ORIG_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$ORIG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ORIG_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$ORIG_ID" ] || cv_fail "prerequisite registration did not return user.id" $LINENO

DUP_PAYLOAD="$(jq -n \
  --arg name "$OTHER_NAME" \
  --arg email "$ORIG_EMAIL" \
  --arg password "$OTHER_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"

# When
cv_step When "visitor attempts to register with the email already in use" $LINENO
cv_http POST /auth/register "$DUP_PAYLOAD"
DUP_STATUS="$CV_HTTP_STATUS"
DUP_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify duplicate registration is refused and existing account is unchanged" $LINENO
[ "$DUP_STATUS" = "409" ] || cv_fail "expected HTTP 409 for duplicate email registration got $DUP_STATUS: $DUP_BODY" $LINENO

DUP_TOKEN="$(printf '%s' "$DUP_BODY" | jq -r '.token // empty' 2>/dev/null || true)"
[ -z "$DUP_TOKEN" ] || cv_fail "expected no token on refused duplicate registration, got non-empty token" $LINENO

ORIG_LOGIN_PAYLOAD="$(jq -n --arg email "$ORIG_EMAIL" --arg password "$ORIG_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ORIG_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected existing user to still log in with original password, got HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

CHECK_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
CHECK_NAME="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.name // empty')"
CHECK_EMAIL="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.email // empty')"
CHECK_ROLE="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role // empty')"

[ "$CHECK_ID" = "$ORIG_ID" ] || cv_fail "expected existing user.id '$ORIG_ID' got '$CHECK_ID'" $LINENO
[ "$CHECK_NAME" = "$ORIG_NAME" ] || cv_fail "expected existing user.name '$ORIG_NAME' unchanged, got '$CHECK_NAME'" $LINENO
[ "$CHECK_EMAIL" = "$ORIG_EMAIL" ] || cv_fail "expected existing user.email '$ORIG_EMAIL' unchanged, got '$CHECK_EMAIL'" $LINENO
[ "$CHECK_ROLE" = "CUSTOMER" ] || cv_fail "expected existing user.role 'CUSTOMER' unchanged, got '$CHECK_ROLE'" $LINENO

OTHER_LOGIN_PAYLOAD="$(jq -n --arg email "$ORIG_EMAIL" --arg password "$OTHER_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$OTHER_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected second visitor password to be rejected with HTTP 401, got $CV_HTTP_STATUS" $LINENO

# Cleanup
cv_step Cleanup "no deletable user endpoint exists; unique email isolates test user" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_2"
