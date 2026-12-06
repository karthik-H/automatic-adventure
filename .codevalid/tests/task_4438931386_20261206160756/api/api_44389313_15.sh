#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Invalid Restock Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product to test invalid restock quantities ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin, create a product, and set initial available quantity to 6" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product and set initial stock to 6" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":6}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 seeding initial stock got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin attempts to restock with 0, then -5, then 2.5" $LINENO
cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":0}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
ZERO_STATUS="$CV_HTTP_STATUS"
ZERO_BODY="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":-5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
NEG_STATUS="$CV_HTTP_STATUS"
NEG_BODY="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":2.5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
FRAC_STATUS="$CV_HTTP_STATUS"
FRAC_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify zero, negative, and fractional restock requests are refused and quantity remains 6" $LINENO
[ "$ZERO_STATUS" = "400" ] || cv_fail "expected HTTP 400 for restock quantity 0 got $ZERO_STATUS: $ZERO_BODY" $LINENO
[ "$NEG_STATUS" = "400" ] || cv_fail "expected HTTP 400 for restock quantity -5 got $NEG_STATUS: $NEG_BODY" $LINENO
[ "$FRAC_STATUS" = "400" ] || cv_fail "expected HTTP 400 for restock quantity 2.5 got $FRAC_STATUS: $FRAC_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

VIEW_QTY="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$VIEW_QTY" = "6" ] || cv_fail "expected quantityAvailable to remain 6 after invalid restocks got '$VIEW_QTY': $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_15"
