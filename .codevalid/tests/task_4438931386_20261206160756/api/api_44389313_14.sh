#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Restock Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product to test positive whole-number restocking ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin, create a product, and set initial stock to 3" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product and seed initial stock of 3" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":3}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 seeding initial stock got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin restocks the product with 10 additional units via POST /products/:id/restock" $LINENO
cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
RESTOCK_STATUS="$CV_HTTP_STATUS"
RESTOCK_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify available quantity increased by exactly 10 (from 3 to 13)" $LINENO
[ "$RESTOCK_STATUS" = "200" ] || cv_fail "expected HTTP 200 from POST /products/${PRODUCT_ID}/restock got $RESTOCK_STATUS: $RESTOCK_BODY" $LINENO

RESTOCK_QTY="$(printf '%s' "$RESTOCK_BODY" | jq -r '.quantityAvailable')"
[ "$RESTOCK_QTY" = "13" ] || cv_fail "expected restock response quantityAvailable 13 got '$RESTOCK_QTY': $RESTOCK_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

VIEW_QTY="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$VIEW_QTY" = "13" ] || cv_fail "expected viewed quantityAvailable 13 after restock got '$VIEW_QTY': $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_14"
