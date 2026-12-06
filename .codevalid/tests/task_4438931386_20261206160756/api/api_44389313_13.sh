#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Zero Stock Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product created with attempted starting quantity ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin and prepare create payload including starting quantity fields" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description, quantityAvailable: 50, quantity: 50}')"

# When
cv_step When "admin creates a product while supplying a starting quantity in the request body" $LINENO
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify the newly created product starts with available quantity 0" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_BODY" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in create response, got: $CREATE_BODY" $LINENO

CREATE_QTY="$(printf '%s' "$CREATE_BODY" | jq -r '.quantityAvailable')"
[ "$CREATE_QTY" = "0" ] || cv_fail "expected newly created product quantityAvailable to be 0 in create response got '$CREATE_QTY': $CREATE_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

VIEW_QTY="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$VIEW_QTY" = "0" ] || cv_fail "expected viewed quantityAvailable to be 0 got '$VIEW_QTY': $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_13"
