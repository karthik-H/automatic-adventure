#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Exact Stock Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for exact stock boundary test ${CASE_SUFFIX}"
CUST_NAME="Boundary Buyer ${CASE_SUFFIX}"
CUST_EMAIL="boundary_${CASE_SUFFIX}@example.com"
CUST_PASSWORD="Password123_${CASE_SUFFIX}"

# Given
cv_step Given "create a product with 4 units in stock and register a customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 4 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":4}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUST_NAME" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO
[ -n "$CUST_ID" ] || cv_fail "expected customer id" $LINENO

EXACT_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 4}')"
EXTRA_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 1}')"

# When
cv_step When "customer purchases all 4 units in stock, then attempts to purchase 1 more unit" $LINENO
cv_http POST /purchases "$EXACT_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
EXACT_STATUS="$CV_HTTP_STATUS"
EXACT_BODY="$CV_HTTP_BODY"

cv_http POST /purchases "$EXTRA_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
EXTRA_STATUS="$CV_HTTP_STATUS"
EXTRA_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify exact-stock purchase succeeds, stock becomes 0, and subsequent purchase is rejected with INSUFFICIENT_STOCK" $LINENO
[ "$EXACT_STATUS" = "201" ] || cv_fail "expected HTTP 201 buying exact remaining stock got $EXACT_STATUS: $EXACT_BODY" $LINENO

PURCHASE_ID="$(printf '%s' "$EXACT_BODY" | jq -r '.id // empty')"
BUY_USER_ID="$(printf '%s' "$EXACT_BODY" | jq -r '.userId // empty')"
BUY_PRODUCT_ID="$(printf '%s' "$EXACT_BODY" | jq -r '.productId // empty')"
BUY_QUANTITY="$(printf '%s' "$EXACT_BODY" | jq -r '.quantity // empty')"

[ -n "$PURCHASE_ID" ] || cv_fail "expected purchase id, got: $EXACT_BODY" $LINENO
[ "$BUY_USER_ID" = "$CUST_ID" ] || cv_fail "expected purchase userId '$CUST_ID' got '$BUY_USER_ID'" $LINENO
[ "$BUY_PRODUCT_ID" = "$PRODUCT_ID" ] || cv_fail "expected purchase productId '$PRODUCT_ID' got '$BUY_PRODUCT_ID'" $LINENO
[ "$BUY_QUANTITY" = "4" ] || cv_fail "expected purchase quantity '4' got '$BUY_QUANTITY'" $LINENO

[ "$EXTRA_STATUS" = "409" ] || cv_fail "expected HTTP 409 for purchase after stock reached 0 got $EXTRA_STATUS: $EXTRA_BODY" $LINENO
EXTRA_CODE="$(printf '%s' "$EXTRA_BODY" | jq -r '.error.code // empty')"
[ "$EXTRA_CODE" = "INSUFFICIENT_STOCK" ] || cv_fail "expected error.code 'INSUFFICIENT_STOCK' got '$EXTRA_CODE' in: $EXTRA_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
FINAL_STOCK="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$FINAL_STOCK" = "0" ] || cv_fail "expected final stock 0 got '$FINAL_STOCK'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$PURCHASE_COUNT" = "1" ] || cv_fail "expected exactly 1 purchase recorded for product ${PRODUCT_ID}, got $PURCHASE_COUNT: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "purchased product cannot be deleted via API by design; unique suffix isolates test data" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_3"
