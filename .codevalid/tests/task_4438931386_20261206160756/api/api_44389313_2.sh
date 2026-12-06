#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
ONLY_DESC="Description without name ${CASE_SUFFIX}"
ONLY_NAME="Name without description ${CASE_SUFFIX}"
UNEXPECTED_ID_1=""
UNEXPECTED_ID_2=""

# Given
cv_step Given "sign in as admin and prepare invalid product payloads missing name or description" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token from login" $LINENO

MISSING_NAME_PAYLOAD="$(jq -n --arg description "$ONLY_DESC" '{description: $description}')"
MISSING_DESC_PAYLOAD="$(jq -n --arg name "$ONLY_NAME" '{name: $name}')"

# When
cv_step When "admin attempts to create a product without name and then without description" $LINENO
cv_http POST /products "$MISSING_NAME_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
NO_NAME_STATUS="$CV_HTTP_STATUS"
NO_NAME_BODY="$CV_HTTP_BODY"
UNEXPECTED_ID_1="$(printf '%s' "$NO_NAME_BODY" | jq -r '.id // empty' 2>/dev/null || true)"

cv_http POST /products "$MISSING_DESC_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
NO_DESC_STATUS="$CV_HTTP_STATUS"
NO_DESC_BODY="$CV_HTTP_BODY"
UNEXPECTED_ID_2="$(printf '%s' "$NO_DESC_BODY" | jq -r '.id // empty' 2>/dev/null || true)"

# Then
cv_step Then "verify both invalid product creation requests are refused and no products were created" $LINENO
[ "$NO_NAME_STATUS" = "400" ] || cv_fail "expected HTTP 400 when creating product with missing name got $NO_NAME_STATUS: $NO_NAME_BODY" $LINENO
[ "$NO_DESC_STATUS" = "400" ] || cv_fail "expected HTTP 400 when creating product with missing description got $NO_DESC_STATUS: $NO_DESC_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

FOUND_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --arg d "$ONLY_DESC" --arg n "$ONLY_NAME" '[.[] | select(.description == $d or .name == $n)] | length')"
[ "$FOUND_COUNT" = "0" ] || cv_fail "expected no product to be created for missing name/description, found $FOUND_COUNT matching products" $LINENO

# Cleanup
cv_step Cleanup "remove any unexpectedly created products" $LINENO
if [ -n "$UNEXPECTED_ID_1" ]; then
  cv_http DELETE "/products/${UNEXPECTED_ID_1}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi
if [ -n "$UNEXPECTED_ID_2" ]; then
  cv_http DELETE "/products/${UNEXPECTED_ID_2}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_44389313_2"
