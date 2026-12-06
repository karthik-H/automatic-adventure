#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
CUSTOMER_NAME="Viewer ${CASE_SUFFIX}"
CUSTOMER_EMAIL="viewer_${CASE_SUFFIX}@example.com"
CUSTOMER_PASSWORD="Password123_${CASE_SUFFIX}"
P1_NAME="List Alpha ${CASE_SUFFIX}"
P1_DESC="First catalog product ${CASE_SUFFIX}"
P2_NAME="List Beta ${CASE_SUFFIX}"
P2_DESC="Second catalog product ${CASE_SUFFIX}"
P1_ID=""
P2_ID=""

# Given
cv_step Given "seed two products as admin and register a non-admin signed-in user" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

cv_prereq "create first product and restock with 5 units" $LINENO
P1_PAYLOAD="$(jq -n --arg name "$P1_NAME" --arg description "$P1_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$P1_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product 1 got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
P1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$P1_ID" ] || cv_fail "expected product 1 id" $LINENO

cv_http POST "/products/${P1_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product 1 got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "create second product with default 0 stock" $LINENO
P2_PAYLOAD="$(jq -n --arg name "$P2_NAME" --arg description "$P2_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$P2_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product 2 got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
P2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$P2_ID" ] || cv_fail "expected product 2 id" $LINENO

cv_prereq "register non-admin customer user" $LINENO
REG_PAYLOAD="$(jq -n --arg name "$CUSTOMER_NAME" --arg email "$CUSTOMER_EMAIL" --arg password "$CUSTOMER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$USER_TOKEN" ] || cv_fail "expected non-empty customer token" $LINENO

# When
cv_step When "signed-in non-admin user requests GET /products" $LINENO
cv_http GET /products "" -H "Authorization: Bearer ${USER_TOKEN}"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify product list returns each product with name, description, available quantity, average rating and rating count" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $LIST_STATUS: $LIST_BODY" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || cv_fail "expected JSON array from GET /products got: $LIST_BODY" $LINENO

P1_OBJ="$(printf '%s' "$LIST_BODY" | jq --argjson id "$P1_ID" '.[] | select(.id == $id)')"
P2_OBJ="$(printf '%s' "$LIST_BODY" | jq --argjson id "$P2_ID" '.[] | select(.id == $id)')"
[ -n "$P1_OBJ" ] || cv_fail "expected product ${P1_ID} in GET /products response" $LINENO
[ -n "$P2_OBJ" ] || cv_fail "expected product ${P2_ID} in GET /products response" $LINENO

[ "$(printf '%s' "$P1_OBJ" | jq -r '.name')" = "$P1_NAME" ] || cv_fail "expected P1 name '$P1_NAME' got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r '.description')" = "$P1_DESC" ] || cv_fail "expected P1 description '$P1_DESC' got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r '.quantityAvailable')" = "5" ] || cv_fail "expected P1 quantityAvailable 5 got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r 'has("averageRating")')" = "true" ] || cv_fail "expected P1 to include averageRating field, got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r '.averageRating')" = "null" ] || cv_fail "expected unrated P1 averageRating to be null, got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r 'has("ratingCount")')" = "true" ] || cv_fail "expected P1 to include ratingCount field, got: $P1_OBJ" $LINENO
[ "$(printf '%s' "$P1_OBJ" | jq -r '.ratingCount')" = "0" ] || cv_fail "expected unrated P1 ratingCount to be 0, got: $P1_OBJ" $LINENO

[ "$(printf '%s' "$P2_OBJ" | jq -r '.name')" = "$P2_NAME" ] || cv_fail "expected P2 name '$P2_NAME' got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r '.description')" = "$P2_DESC" ] || cv_fail "expected P2 description '$P2_DESC' got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r '.quantityAvailable')" = "0" ] || cv_fail "expected P2 quantityAvailable 0 got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r 'has("averageRating")')" = "true" ] || cv_fail "expected P2 to include averageRating field, got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r '.averageRating')" = "null" ] || cv_fail "expected unrated P2 averageRating to be null, got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r 'has("ratingCount")')" = "true" ] || cv_fail "expected P2 to include ratingCount field, got: $P2_OBJ" $LINENO
[ "$(printf '%s' "$P2_OBJ" | jq -r '.ratingCount')" = "0" ] || cv_fail "expected unrated P2 ratingCount to be 0, got: $P2_OBJ" $LINENO

# Cleanup
cv_step Cleanup "delete created test products" $LINENO
if [ -n "$P1_ID" ]; then
  cv_http DELETE "/products/${P1_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi
if [ -n "$P2_ID" ]; then
  cv_http DELETE "/products/${P2_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_4"
