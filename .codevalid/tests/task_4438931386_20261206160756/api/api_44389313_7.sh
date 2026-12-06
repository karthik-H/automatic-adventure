#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Deletable Product ${CASE_SUFFIX}"
PRODUCT_DESC="Never purchased product ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin and create a product that has never been purchased" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create unpurchased product" $LINENO
CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

# When
cv_step When "admin deletes the unpurchased product via DELETE /products/:id" $LINENO
cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
DELETE_STATUS="$CV_HTTP_STATUS"
DELETE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify delete succeeded and product is gone from both list and single view" $LINENO
[ "$DELETE_STATUS" = "204" ] || cv_fail "expected HTTP 204 from DELETE /products/${PRODUCT_ID} got $DELETE_STATUS: $DELETE_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

MATCH_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson id "$PRODUCT_ID" '[.[] | select(.id == $id)] | length')"
[ "$MATCH_COUNT" = "0" ] || cv_fail "expected deleted product ${PRODUCT_ID} not to appear in GET /products list" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "404" ] || cv_fail "expected HTTP 404 viewing deleted product ${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "product was already deleted by the scenario under test" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_7"
