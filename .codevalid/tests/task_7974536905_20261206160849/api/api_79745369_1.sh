#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Direct Buy Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for direct purchase test ${CASE_SUFFIX}"
CUST_NAME="Customer ${CASE_SUFFIX}"
CUST_EMAIL="cust_${CASE_SUFFIX}@example.com"
CUST_PASSWORD="Password123_${CASE_SUFFIX}"

# Given
cv_step Given "sign in as admin, create a product with 10 units in stock, and register a customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 10 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected numeric product id from POST /products" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register a customer" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUST_NAME" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO
[ -n "$CUST_ID" ] || cv_fail "expected customer user.id" $LINENO

PURCHASE_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 3}')"

# When
cv_step When "customer directly purchases 3 units of the product via POST /purchases" $LINENO
cv_http POST /purchases "$PURCHASE_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify purchase is recorded with buyer, product, quantity, and time, and stock is lowered by 3" $LINENO
[ "$BUY_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /purchases got $BUY_STATUS: $BUY_BODY" $LINENO

PURCHASE_ID="$(printf '%s' "$BUY_BODY" | jq -r '.id // empty')"
BUY_USER_ID="$(printf '%s' "$BUY_BODY" | jq -r '.userId // empty')"
BUY_PRODUCT_ID="$(printf '%s' "$BUY_BODY" | jq -r '.productId // empty')"
BUY_QUANTITY="$(printf '%s' "$BUY_BODY" | jq -r '.quantity // empty')"
BUY_CREATED_AT="$(printf '%s' "$BUY_BODY" | jq -r '.createdAt // empty')"

[ -n "$PURCHASE_ID" ] || cv_fail "expected purchase id in response, got: $BUY_BODY" $LINENO
[ "$BUY_USER_ID" = "$CUST_ID" ] || cv_fail "expected purchase userId '$CUST_ID' got '$BUY_USER_ID'" $LINENO
[ "$BUY_PRODUCT_ID" = "$PRODUCT_ID" ] || cv_fail "expected purchase productId '$PRODUCT_ID' got '$BUY_PRODUCT_ID'" $LINENO
[ "$BUY_QUANTITY" = "3" ] || cv_fail "expected purchase quantity '3' got '$BUY_QUANTITY'" $LINENO
[ -n "$BUY_CREATED_AT" ] || cv_fail "expected non-empty createdAt in purchase response, got: $BUY_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
REMAINING_STOCK="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$REMAINING_STOCK" = "7" ] || cv_fail "expected remaining stock 7 after purchasing 3 of 10, got '$REMAINING_STOCK'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${CUST_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
RECORDED="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson id "$PURCHASE_ID" '[.[] | select(.id == $id)] | length')"
[ "$RECORDED" = "1" ] || cv_fail "expected purchase ${PURCHASE_ID} to appear in GET /purchases, got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "purchased product cannot be deleted via API by design; unique suffix isolates test data" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_1"
