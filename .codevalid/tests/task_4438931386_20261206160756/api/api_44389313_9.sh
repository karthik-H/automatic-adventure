#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Protected Item ${CASE_SUFFIX}"
PRODUCT_DESC="Confidential catalog description ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "seed a stocked product as admin to verify anonymous access is blocked" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create and restock a product" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":9}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "unauthenticated visitor requests GET /products and GET /products/:id" $LINENO
cv_http GET /products
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

cv_http GET "/products/${PRODUCT_ID}"
ITEM_STATUS="$CV_HTTP_STATUS"
ITEM_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both unauthenticated requests are refused and leak no product, quantity, or rating data" $LINENO
if [ "$LIST_STATUS" -lt 400 ] || [ "$LIST_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal for unauthenticated GET /products got $LIST_STATUS: $LIST_BODY" $LINENO
fi
if [ "$ITEM_STATUS" -lt 400 ] || [ "$ITEM_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal for unauthenticated GET /products/${PRODUCT_ID} got $ITEM_STATUS: $ITEM_BODY" $LINENO
fi

case "$LIST_BODY" in
  *"$PRODUCT_NAME"*|*"$PRODUCT_DESC"*|*quantityAvailable*|*averageRating*|*ratingCount*)
    cv_fail "unauthenticated GET /products leaked product/inventory/rating data: $LIST_BODY" $LINENO
    ;;
esac

case "$ITEM_BODY" in
  *"$PRODUCT_NAME"*|*"$PRODUCT_DESC"*|*quantityAvailable*|*averageRating*|*ratingCount*)
    cv_fail "unauthenticated GET /products/${PRODUCT_ID} leaked product/inventory/rating data: $ITEM_BODY" $LINENO
    ;;
esac

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_9"
