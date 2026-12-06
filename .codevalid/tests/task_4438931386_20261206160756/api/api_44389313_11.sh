#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Regular Editor ${CASE_SUFFIX}"
CUSTOMER_EMAIL="regular_edit_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
ORIG_NAME="Protected Edit Item ${CASE_SUFFIX}"
ORIG_DESC="Original intact description ${CASE_SUFFIX}"
TAMPER_NAME="Tampered Name ${CASE_SUFFIX}"
TAMPER_DESC="Tampered description ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "create a stocked product as admin and register a non-admin customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product and restock to 4 units" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$ORIG_NAME" --arg description "$ORIG_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":4}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register non-admin customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

TAMPER_PAYLOAD="$(jq -n --arg name "$TAMPER_NAME" --arg description "$TAMPER_DESC" '{name: $name, description: $description}')"

# When
cv_step When "non-admin customer attempts to edit the product via PATCH /products/:id" $LINENO
cv_http PATCH "/products/${PRODUCT_ID}" "$TAMPER_PAYLOAD" -H "Authorization: Bearer ${USER_TOKEN}"
PATCH_STATUS="$CV_HTTP_STATUS"
PATCH_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify edit request is refused and product details remain unchanged" $LINENO
if [ "$PATCH_STATUS" -lt 400 ] || [ "$PATCH_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal when non-admin calls PATCH /products/${PRODUCT_ID} got $PATCH_STATUS: $PATCH_BODY" $LINENO
fi

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product back got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name')" = "$ORIG_NAME" ] || cv_fail "product name was modified by non-admin: expected '$ORIG_NAME' got: $CV_HTTP_BODY" $LINENO
[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description')" = "$ORIG_DESC" ] || cv_fail "product description was modified by non-admin: expected '$ORIG_DESC' got: $CV_HTTP_BODY" $LINENO
[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')" = "4" ] || cv_fail "product quantityAvailable changed unexpectedly: expected 4 got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_11"
