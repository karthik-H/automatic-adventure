#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Customer ${CASE_SUFFIX}"
CUSTOMER_EMAIL="customer_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
PRODUCT_NAME="Priceless Item ${CASE_SUFFIX}"
PRODUCT_DESC="Item created with ignored price ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin and register a signed-in customer" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "register regular customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 from customer POST /auth/register got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token from register" $LINENO

CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description, price: 49.99}')"

# When
cv_step When "admin creates a product with a price field included in the request" $LINENO
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify no price is stored or returned in create, product list, or single product views" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_BODY" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in create response, got: $CREATE_BODY" $LINENO

CREATE_HAS_PRICE="$(printf '%s' "$CREATE_BODY" | jq -r 'has("price")')"
[ "$CREATE_HAS_PRICE" = "false" ] || cv_fail "expected create response not to contain price field, got: $CREATE_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${USER_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

LIST_ITEM="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson id "$PRODUCT_ID" '.[] | select(.id == $id)')"
[ -n "$LIST_ITEM" ] || cv_fail "expected product ${PRODUCT_ID} to appear in GET /products list" $LINENO
LIST_HAS_PRICE="$(printf '%s' "$LIST_ITEM" | jq -r 'has("price")')"
[ "$LIST_HAS_PRICE" = "false" ] || cv_fail "expected list view product not to contain price field, got: $LIST_ITEM" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${USER_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

VIEW_HAS_PRICE="$(printf '%s' "$CV_HTTP_BODY" | jq -r 'has("price")')"
[ "$VIEW_HAS_PRICE" = "false" ] || cv_fail "expected single product view not to contain price field, got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_3"
