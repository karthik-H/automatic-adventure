#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"
CASE_SUFFIX="$(date +%s%N)_$$"
ADMIN_TOKEN=""
CREATED_PRODUCT_ID=""

# Given
cv_step Given "setup has run with configured ADMIN_EMAIL and ADMIN_PASSWORD" $LINENO
[ -n "$ADMIN_EMAIL" ] || cv_fail "ADMIN_EMAIL is not configured" $LINENO
[ -n "$ADMIN_PASSWORD" ] || cv_fail "ADMIN_PASSWORD is not configured" $LINENO

EXPECTED_ADMIN_EMAIL="$(printf '%s' "$ADMIN_EMAIL" | tr '[:upper:]' '[:lower:]')"
LOGIN_PAYLOAD="$(jq -n \
  --arg email "$ADMIN_EMAIL" \
  --arg password "$ADMIN_PASSWORD" \
  '{email: $email, password: $password}')"

# When
cv_step When "log in with the configured admin email and password" $LINENO
cv_http POST /auth/login "$LOGIN_PAYLOAD"
LOGIN_STATUS="$CV_HTTP_STATUS"
LOGIN_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify seeded admin login succeeds with ADMIN role and can perform admin actions" $LINENO
[ "$LOGIN_STATUS" = "200" ] || cv_fail "expected HTTP 200 logging in as configured admin got $LOGIN_STATUS: $LOGIN_BODY" $LINENO

ADMIN_TOKEN="$(printf '%s' "$LOGIN_BODY" | jq -r '.token // empty')"
ADMIN_USER_EMAIL="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.email // empty')"
ADMIN_USER_ROLE="$(printf '%s' "$LOGIN_BODY" | jq -r '.user.role // empty')"

[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty token for seeded admin login" $LINENO
[ "$ADMIN_USER_EMAIL" = "$EXPECTED_ADMIN_EMAIL" ] || cv_fail "expected admin email '$EXPECTED_ADMIN_EMAIL' got '$ADMIN_USER_EMAIL'" $LINENO
[ "$ADMIN_USER_ROLE" = "ADMIN" ] || cv_fail "expected seeded admin role 'ADMIN' got '$ADMIN_USER_ROLE'" $LINENO

PROD_PAYLOAD="$(jq -n \
  --arg name "AdminSeedVerify_${CASE_SUFFIX}" \
  --arg description "Verifies seeded admin privileges" \
  '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected seeded admin to create product (HTTP 201), got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CREATED_PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CREATED_PRODUCT_ID" ] || cv_fail "expected created product id from POST /products" $LINENO

# Cleanup
cv_step Cleanup "remove the temporary product created during admin role verification" $LINENO
if [ -n "$CREATED_PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${CREATED_PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
  [ "$CV_HTTP_STATUS" = "204" ] || cv_fail "cleanup failed to delete product ${CREATED_PRODUCT_ID}: HTTP $CV_HTTP_STATUS" $LINENO
fi
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_4"
