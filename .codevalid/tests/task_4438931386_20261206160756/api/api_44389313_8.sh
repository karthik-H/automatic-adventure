#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
BUYER_NAME="Buyer ${CASE_SUFFIX}"
BUYER_EMAIL="buyer_${CASE_SUFFIX}@example.com"
BUYER_PASSWORD="Password123_${CASE_SUFFIX}"
PRODUCT_NAME="Purchased Product ${CASE_SUFFIX}"
PRODUCT_DESC="Product with purchase history ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "create and stock a product as admin, then purchase it as a customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product and restock with 5 units" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer and purchase 1 unit of the product" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$BUYER_NAME" --arg email "$BUYER_EMAIL" --arg password "$BUYER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
BUYER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$BUYER_TOKEN" ] || cv_fail "expected non-empty buyer token" $LINENO

PURCHASE_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 1}')"
cv_http POST /purchases "$PURCHASE_PAYLOAD" -H "Authorization: Bearer ${BUYER_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 purchasing product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin attempts to delete the purchased product via DELETE /products/:id" $LINENO
cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
DELETE_STATUS="$CV_HTTP_STATUS"
DELETE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify delete is refused with 409 and the product remains in the list unchanged" $LINENO
[ "$DELETE_STATUS" = "409" ] || cv_fail "expected HTTP 409 refusing deletion of purchased product got $DELETE_STATUS: $DELETE_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

LIST_ITEM="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson id "$PRODUCT_ID" '.[] | select(.id == $id)')"
[ -n "$LIST_ITEM" ] || cv_fail "expected purchased product ${PRODUCT_ID} to remain in GET /products list" $LINENO
[ "$(printf '%s' "$LIST_ITEM" | jq -r '.name')" = "$PRODUCT_NAME" ] || cv_fail "expected product name unchanged '$PRODUCT_NAME' got: $LIST_ITEM" $LINENO
[ "$(printf '%s' "$LIST_ITEM" | jq -r '.description')" = "$PRODUCT_DESC" ] || cv_fail "expected product description unchanged '$PRODUCT_DESC' got: $LIST_ITEM" $LINENO
[ "$(printf '%s' "$LIST_ITEM" | jq -r '.quantityAvailable')" = "4" ] || cv_fail "expected product quantityAvailable unchanged at 4 got: $LIST_ITEM" $LINENO

# Cleanup
cv_step Cleanup "purchased product cannot be deleted via API by design; unique suffix isolates test data" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_8"
