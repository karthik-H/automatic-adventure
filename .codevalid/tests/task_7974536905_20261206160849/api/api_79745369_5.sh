#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Invalid Qty Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for invalid purchase quantity test ${CASE_SUFFIX}"
CUST_NAME="Invalid Qty Buyer ${CASE_SUFFIX}"
CUST_EMAIL="invalidqty_${CASE_SUFFIX}@example.com"
CUST_PASSWORD="Password123_${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "create a product with 8 units in stock and register a customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 8 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":8}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUST_NAME" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUST_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

ZERO_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 0}')"
NEG_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: -2}')"
FRAC_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 1.5}')"

# When
cv_step When "customer attempts to purchase with quantity 0, -2, and 1.5" $LINENO
cv_http POST /purchases "$ZERO_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
ZERO_STATUS="$CV_HTTP_STATUS"
ZERO_BODY="$CV_HTTP_BODY"

cv_http POST /purchases "$NEG_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
NEG_STATUS="$CV_HTTP_STATUS"
NEG_BODY="$CV_HTTP_BODY"

cv_http POST /purchases "$FRAC_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
FRAC_STATUS="$CV_HTTP_STATUS"
FRAC_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify all invalid quantity attempts are rejected, no purchase is recorded, and stock remains 8" $LINENO
[ "$ZERO_STATUS" = "400" ] || cv_fail "expected HTTP 400 for purchase quantity 0 got $ZERO_STATUS: $ZERO_BODY" $LINENO
[ "$NEG_STATUS" = "400" ] || cv_fail "expected HTTP 400 for purchase quantity -2 got $NEG_STATUS: $NEG_BODY" $LINENO
[ "$FRAC_STATUS" = "400" ] || cv_fail "expected HTTP 400 for purchase quantity 1.5 got $FRAC_STATUS: $FRAC_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
STOCK_AFTER="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$STOCK_AFTER" = "8" ] || cv_fail "expected stock to remain 8 after invalid purchases, got '$STOCK_AFTER'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$PURCHASE_COUNT" = "0" ] || cv_fail "expected 0 purchases recorded after invalid quantity attempts, got $PURCHASE_COUNT: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete unpurchased test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_5"
