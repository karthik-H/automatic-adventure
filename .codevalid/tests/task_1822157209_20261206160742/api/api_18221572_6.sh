#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"
CASE_SUFFIX="$(date +%s%N)_$$"
PROD_NAME="AuthProtected_${CASE_SUFFIX}"
PROD_DESC="OriginalProtectedDesc_${CASE_SUFFIX}"
USER_EMAIL="tamper_${CASE_SUFFIX}@example.com"
USER_PASSWORD="TamperPass123_${CASE_SUFFIX}"
ADMIN_TOKEN=""
PROD_ID=""

# Given
cv_step Given "seed a protected product as admin and obtain a tampered JWT" $LINENO
cv_prereq "sign in as seeded admin" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "prerequisite admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "prerequisite admin login returned empty token" $LINENO

cv_prereq "create protected product to verify no data is exposed or modified" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PROD_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD_ID" ] || cv_fail "prerequisite product creation returned empty id" $LINENO

cv_prereq "register a user to construct a tampered JWT from a real token" $LINENO
REG_PAYLOAD="$(jq -n --arg name "TamperUser" --arg email "$USER_EMAIL" --arg password "$USER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite user registration failed with HTTP $CV_HTTP_STATUS" $LINENO
VALID_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$VALID_TOKEN" ] || cv_fail "prerequisite registration returned empty token" $LINENO

TOKEN_HEADER_PAYLOAD="${VALID_TOKEN%.*}"
TAMPERED_TOKEN="${TOKEN_HEADER_PAYLOAD}.tampered_invalid_signature"
PATCH_PAYLOAD="$(jq -n --arg name "TamperedName_${CASE_SUFFIX}" '{name: $name}')"

# When
cv_step When "call protected endpoints with no credentials and with tampered credentials" $LINENO
cv_http GET "/products/${PROD_ID}"
NOAUTH_READ_STATUS="$CV_HTTP_STATUS"
NOAUTH_READ_BODY="$CV_HTTP_BODY"

cv_http GET "/products/${PROD_ID}" "" -H "Authorization: Bearer ${TAMPERED_TOKEN}"
TAMPERED_READ_STATUS="$CV_HTTP_STATUS"
TAMPERED_READ_BODY="$CV_HTTP_BODY"

cv_http PATCH "/products/${PROD_ID}" "$PATCH_PAYLOAD"
NOAUTH_WRITE_STATUS="$CV_HTTP_STATUS"
NOAUTH_WRITE_BODY="$CV_HTTP_BODY"

cv_http PATCH "/products/${PROD_ID}" "$PATCH_PAYLOAD" -H "Authorization: Bearer ${TAMPERED_TOKEN}"
TAMPERED_WRITE_STATUS="$CV_HTTP_STATUS"
TAMPERED_WRITE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify all unauthenticated and tampered requests are rejected with 401 and no data is leaked or changed" $LINENO
[ "$NOAUTH_READ_STATUS" = "401" ] || cv_fail "expected HTTP 401 for GET /products/${PROD_ID} without credentials got $NOAUTH_READ_STATUS: $NOAUTH_READ_BODY" $LINENO
[ "$TAMPERED_READ_STATUS" = "401" ] || cv_fail "expected HTTP 401 for GET /products/${PROD_ID} with tampered token got $TAMPERED_READ_STATUS: $TAMPERED_READ_BODY" $LINENO
[ "$NOAUTH_WRITE_STATUS" = "401" ] || cv_fail "expected HTTP 401 for PATCH /products/${PROD_ID} without credentials got $NOAUTH_WRITE_STATUS: $NOAUTH_WRITE_BODY" $LINENO
[ "$TAMPERED_WRITE_STATUS" = "401" ] || cv_fail "expected HTTP 401 for PATCH /products/${PROD_ID} with tampered token got $TAMPERED_WRITE_STATUS: $TAMPERED_WRITE_BODY" $LINENO

case "$NOAUTH_READ_BODY" in
  *"$PROD_NAME"*|*"$PROD_DESC"*) cv_fail "security violation: unauthenticated response leaked protected product data: $NOAUTH_READ_BODY" $LINENO ;;
esac
case "$TAMPERED_READ_BODY" in
  *"$PROD_NAME"*|*"$PROD_DESC"*) cv_fail "security violation: tampered-token response leaked protected product data: $TAMPERED_READ_BODY" $LINENO ;;
esac

cv_http GET "/products/${PROD_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading back product as admin got $CV_HTTP_STATUS" $LINENO
CURRENT_NAME="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
CURRENT_DESC="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description // empty')"
[ "$CURRENT_NAME" = "$PROD_NAME" ] || cv_fail "security violation: product name changed to '$CURRENT_NAME' (expected '$PROD_NAME')" $LINENO
[ "$CURRENT_DESC" = "$PROD_DESC" ] || cv_fail "security violation: product description changed to '$CURRENT_DESC' (expected '$PROD_DESC')" $LINENO

# Cleanup
cv_step Cleanup "delete the temporary product created for authentication testing" $LINENO
if [ -n "$PROD_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PROD_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
  [ "$CV_HTTP_STATUS" = "204" ] || cv_fail "cleanup failed to delete product ${PROD_ID}: HTTP $CV_HTTP_STATUS" $LINENO
fi
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_6"
