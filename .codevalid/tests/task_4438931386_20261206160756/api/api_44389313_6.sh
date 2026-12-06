#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
ORIG_NAME="Original Product ${CASE_SUFFIX}"
ORIG_DESC="Original description ${CASE_SUFFIX}"
UPDATED_NAME="Updated Product ${CASE_SUFFIX}"
UPDATED_DESC="Updated description ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin, create a product, and set its available stock to 12" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create product to be edited" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$ORIG_NAME" --arg description "$ORIG_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_prereq "restock product to 12 units" $LINENO
cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":12}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

PATCH_PAYLOAD="$(jq -n --arg name "$UPDATED_NAME" --arg description "$UPDATED_DESC" '{name: $name, description: $description}')"

# When
cv_step When "admin updates the product name and description via PATCH /products/:id" $LINENO
cv_http PATCH "/products/${PRODUCT_ID}" "$PATCH_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
PATCH_STATUS="$CV_HTTP_STATUS"
PATCH_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify updated name and description persist and available quantity remains 12" $LINENO
[ "$PATCH_STATUS" = "200" ] || cv_fail "expected HTTP 200 from PATCH /products/${PRODUCT_ID} got $PATCH_STATUS: $PATCH_BODY" $LINENO

[ "$(printf '%s' "$PATCH_BODY" | jq -r '.name')" = "$UPDATED_NAME" ] || cv_fail "expected patch response name '$UPDATED_NAME' got: $PATCH_BODY" $LINENO
[ "$(printf '%s' "$PATCH_BODY" | jq -r '.description')" = "$UPDATED_DESC" ] || cv_fail "expected patch response description '$UPDATED_DESC' got: $PATCH_BODY" $LINENO
[ "$(printf '%s' "$PATCH_BODY" | jq -r '.quantityAvailable')" = "12" ] || cv_fail "expected patch response quantityAvailable 12 got: $PATCH_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name')" = "$UPDATED_NAME" ] || cv_fail "expected persisted name '$UPDATED_NAME' got: $CV_HTTP_BODY" $LINENO
[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description')" = "$UPDATED_DESC" ] || cv_fail "expected persisted description '$UPDATED_DESC' got: $CV_HTTP_BODY" $LINENO
[ "$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')" = "12" ] || cv_fail "expected persisted quantityAvailable 12 got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_6"
