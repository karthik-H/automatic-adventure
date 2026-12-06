#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Admin Denied Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for admin purchase refusal test ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin and create a product with 5 units in stock" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 5 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

PURCHASE_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 1}')"

# When
cv_step When "signed-in admin attempts to purchase 1 unit of the product via POST /purchases" $LINENO
cv_http POST /purchases "$PURCHASE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify admin purchase is refused with 403, no purchase is recorded, and stock remains 5" $LINENO
[ "$BUY_STATUS" = "403" ] || cv_fail "security violation: expected HTTP 403 refusing admin POST /purchases got $BUY_STATUS: $BUY_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
STOCK_AFTER="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$STOCK_AFTER" = "5" ] || cv_fail "security violation: product stock changed after refused admin purchase, expected 5 got '$STOCK_AFTER'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$PURCHASE_COUNT" = "0" ] || cv_fail "security violation: expected 0 purchases recorded for product ${PRODUCT_ID}, got $PURCHASE_COUNT: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete unpurchased test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_8"
