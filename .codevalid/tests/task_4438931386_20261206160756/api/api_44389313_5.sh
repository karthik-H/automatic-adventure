#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Detail Viewer ${CASE_SUFFIX}"
CUSTOMER_EMAIL="detail_viewer_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
PRODUCT_NAME="Detail Gadget ${CASE_SUFFIX}"
PRODUCT_DESC="Detailed gadget description ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "create a stocked product as admin and register a signed-in user" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product and restock with 7 units" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":7}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register signed-in customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

# When
cv_step When "signed-in user views the individual product via GET /products/:id" $LINENO
cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${USER_TOKEN}"
VIEW_STATUS="$CV_HTTP_STATUS"
VIEW_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify response contains product name, description and quantity available" $LINENO
[ "$VIEW_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $VIEW_STATUS: $VIEW_BODY" $LINENO

VIEW_ID="$(printf '%s' "$VIEW_BODY" | jq -r '.id // empty')"
VIEW_NAME="$(printf '%s' "$VIEW_BODY" | jq -r '.name // empty')"
VIEW_DESC="$(printf '%s' "$VIEW_BODY" | jq -r '.description // empty')"
VIEW_QTY="$(printf '%s' "$VIEW_BODY" | jq -r '.quantityAvailable')"

[ "$VIEW_ID" = "$PRODUCT_ID" ] || cv_fail "expected product id '$PRODUCT_ID' got '$VIEW_ID'" $LINENO
[ "$VIEW_NAME" = "$PRODUCT_NAME" ] || cv_fail "expected product name '$PRODUCT_NAME' got '$VIEW_NAME'" $LINENO
[ "$VIEW_DESC" = "$PRODUCT_DESC" ] || cv_fail "expected product description '$PRODUCT_DESC' got '$VIEW_DESC'" $LINENO
[ "$VIEW_QTY" = "7" ] || cv_fail "expected quantityAvailable 7 got '$VIEW_QTY': $VIEW_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_5"
