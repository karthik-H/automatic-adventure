#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Catalog Widget ${CASE_SUFFIX}"
PRODUCT_DESC="Durable widget description ${CASE_SUFFIX}"
PRODUCT_ID=""

# Given
cv_step Given "sign in as admin and prepare product payload" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

CREATE_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"

# When
cv_step When "admin creates a product with name and description" $LINENO
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify product is created and viewing it returns the same name and description" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_BODY" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
CREATED_NAME="$(printf '%s' "$CREATE_BODY" | jq -r '.name // empty')"
CREATED_DESC="$(printf '%s' "$CREATE_BODY" | jq -r '.description // empty')"

[ -n "$PRODUCT_ID" ] || cv_fail "expected numeric product id in create response, got: $CREATE_BODY" $LINENO
[ "$CREATED_NAME" = "$PRODUCT_NAME" ] || cv_fail "expected created name '$PRODUCT_NAME' got '$CREATED_NAME'" $LINENO
[ "$CREATED_DESC" = "$PRODUCT_DESC" ] || cv_fail "expected created description '$PRODUCT_DESC' got '$CREATED_DESC'" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

VIEW_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
VIEW_NAME="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
VIEW_DESC="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description // empty')"

[ "$VIEW_ID" = "$PRODUCT_ID" ] || cv_fail "expected viewed product id '$PRODUCT_ID' got '$VIEW_ID'" $LINENO
[ "$VIEW_NAME" = "$PRODUCT_NAME" ] || cv_fail "expected viewed name '$PRODUCT_NAME' got '$VIEW_NAME'" $LINENO
[ "$VIEW_DESC" = "$PRODUCT_DESC" ] || cv_fail "expected viewed description '$PRODUCT_DESC' got '$VIEW_DESC'" $LINENO

# Cleanup
cv_step Cleanup "delete created test product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_1"
