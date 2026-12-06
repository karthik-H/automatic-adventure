#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Regular Deleter ${CASE_SUFFIX}"
CUSTOMER_EMAIL="regular_delete_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
PRODUCT_NAME="Protected Delete Item ${CASE_SUFFIX}"
PRODUCT_DESC="Unpurchased item protected from non-admin delete ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "create an unpurchased product as admin and register a non-admin customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create unpurchased product" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_prereq "register non-admin customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

# When
cv_step When "non-admin customer attempts to delete the unpurchased product via DELETE /products/:id" $LINENO
cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${USER_TOKEN}"
DELETE_STATUS="$CV_HTTP_STATUS"
DELETE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify delete request is refused and the product still exists" $LINENO
if [ "$DELETE_STATUS" -lt 400 ] || [ "$DELETE_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal when non-admin calls DELETE /products/${PRODUCT_ID} got $DELETE_STATUS: $DELETE_BODY" $LINENO
fi

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected product ${PRODUCT_ID} to still exist after non-admin delete attempt, got HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name')" = "$PRODUCT_NAME" ] || cv_fail "expected product name '$PRODUCT_NAME' got: $CV_HTTP_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

MATCH_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson id "$PRODUCT_ID" '[.[] | select(.id == $id)] | length')"
[ "$MATCH_COUNT" = "1" ] || cv_fail "expected product ${PRODUCT_ID} to remain in GET /products list, found $MATCH_COUNT" $LINENO

# Cleanup
cv_step Cleanup "delete created test product as admin" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_12"
