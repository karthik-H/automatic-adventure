#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Regular User ${CASE_SUFFIX}"
CUSTOMER_EMAIL="regular_create_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
ATTEMPT_NAME="Unauthorized Product ${CASE_SUFFIX}"
ATTEMPT_DESC="Should never be created ${CASE_SUFFIX}"
UNEXPECTED_ID=""

# Given
cv_step Given "sign in as admin for verification and register a non-admin customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "register non-admin customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

ATTEMPT_PAYLOAD="$(jq -n --arg name "$ATTEMPT_NAME" --arg description "$ATTEMPT_DESC" '{name: $name, description: $description}')"

# When
cv_step When "non-admin customer attempts to create a product via POST /products" $LINENO
cv_http POST /products "$ATTEMPT_PAYLOAD" -H "Authorization: Bearer ${USER_TOKEN}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"
UNEXPECTED_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty' 2>/dev/null || true)"

# Then
cv_step Then "verify request is refused and no product was added to the catalog" $LINENO
if [ "$CREATE_STATUS" -lt 400 ] || [ "$CREATE_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal when non-admin calls POST /products got $CREATE_STATUS: $CREATE_BODY" $LINENO
fi

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

FOUND_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --arg name "$ATTEMPT_NAME" '[.[] | select(.name == $name)] | length')"
[ "$FOUND_COUNT" = "0" ] || cv_fail "non-admin product creation succeeded unexpectedly: found $FOUND_COUNT products named '$ATTEMPT_NAME'" $LINENO

# Cleanup
cv_step Cleanup "remove any unexpectedly created product" $LINENO
if [ -n "$UNEXPECTED_ID" ]; then
  cv_http DELETE "/products/${UNEXPECTED_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_10"
