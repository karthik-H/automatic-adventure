#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"
CASE_SUFFIX="$(date +%s%N)_$$"
PROD_NAME="AdminOwned_${CASE_SUFFIX}"
PROD_DESC="AdminOnlyDesc_${CASE_SUFFIX}"
FORBIDDEN_NEW_NAME="CustomerCreated_${CASE_SUFFIX}"
CUST_EMAIL="customer_${CASE_SUFFIX}@example.com"
CUST_PASSWORD="CustPass123_${CASE_SUFFIX}"
ADMIN_TOKEN=""
CUST_TOKEN=""
PROD_ID=""
UNEXPECTED_PRODUCT_ID=""

# Given
cv_step Given "seed an admin-owned product and sign in as a customer user" $LINENO
cv_prereq "sign in as seeded admin" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "prerequisite admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "prerequisite admin login returned empty token" $LINENO

cv_prereq "create a product as admin" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PROD_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD_ID" ] || cv_fail "prerequisite product creation returned empty id" $LINENO

cv_prereq "register and sign in as a customer" $LINENO
REG_PAYLOAD="$(jq -n --arg name "Regular Customer" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "prerequisite customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_LOGIN_PAYLOAD="$(jq -n --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$CUST_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "prerequisite customer login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_ROLE="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role // empty')"
[ -n "$CUST_TOKEN" ] || cv_fail "prerequisite customer login returned empty token" $LINENO
[ "$CUST_ROLE" = "CUSTOMER" ] || cv_fail "prerequisite expected CUSTOMER role got '$CUST_ROLE'" $LINENO

CREATE_PAYLOAD="$(jq -n --arg name "$FORBIDDEN_NEW_NAME" --arg description "Forbidden" '{name: $name, description: $description}')"
PATCH_PAYLOAD="$(jq -n --arg name "CustomerEdited_${CASE_SUFFIX}" '{name: $name}')"
RESTOCK_PAYLOAD='{"quantity":10}'

# When
cv_step When "signed-in customer attempts admin-only product create, update, restock and delete actions" $LINENO
cv_http POST /products "$CREATE_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

cv_http PATCH "/products/${PROD_ID}" "$PATCH_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
PATCH_STATUS="$CV_HTTP_STATUS"
PATCH_BODY="$CV_HTTP_BODY"

cv_http POST "/products/${PROD_ID}/restock" "$RESTOCK_PAYLOAD" -H "Authorization: Bearer ${CUST_TOKEN}"
RESTOCK_STATUS="$CV_HTTP_STATUS"
RESTOCK_BODY="$CV_HTTP_BODY"

cv_http DELETE "/products/${PROD_ID}" "" -H "Authorization: Bearer ${CUST_TOKEN}"
DELETE_STATUS="$CV_HTTP_STATUS"
DELETE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify all admin-only actions are refused with 403 and no data was created, modified, restocked or deleted" $LINENO
if [ "$CREATE_STATUS" = "200" ] || [ "$CREATE_STATUS" = "201" ]; then
  UNEXPECTED_PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty' 2>/dev/null || true)"
fi
[ "$CREATE_STATUS" = "403" ] || cv_fail "security violation: expected HTTP 403 for customer POST /products got $CREATE_STATUS: $CREATE_BODY" $LINENO
[ "$PATCH_STATUS" = "403" ] || cv_fail "security violation: expected HTTP 403 for customer PATCH /products/${PROD_ID} got $PATCH_STATUS: $PATCH_BODY" $LINENO
[ "$RESTOCK_STATUS" = "403" ] || cv_fail "security violation: expected HTTP 403 for customer POST /products/${PROD_ID}/restock got $RESTOCK_STATUS: $RESTOCK_BODY" $LINENO
[ "$DELETE_STATUS" = "403" ] || cv_fail "security violation: expected HTTP 403 for customer DELETE /products/${PROD_ID} got $DELETE_STATUS: $DELETE_BODY" $LINENO

case "$PATCH_BODY$RESTOCK_BODY$DELETE_BODY" in
  *"$PROD_NAME"*|*"$PROD_DESC"*) cv_fail "security violation: refused response returned product data" $LINENO ;;
esac

cv_http GET "/products/${PROD_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "security violation: expected existing product ${PROD_ID} to still exist, got HTTP $CV_HTTP_STATUS" $LINENO
CURRENT_NAME="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
CURRENT_DESC="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description // empty')"
CURRENT_QTY="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$CURRENT_NAME" = "$PROD_NAME" ] || cv_fail "security violation: product name modified to '$CURRENT_NAME' (expected '$PROD_NAME')" $LINENO
[ "$CURRENT_DESC" = "$PROD_DESC" ] || cv_fail "security violation: product description modified to '$CURRENT_DESC' (expected '$PROD_DESC')" $LINENO
[ "$CURRENT_QTY" = "0" ] || cv_fail "security violation: product stock changed to '$CURRENT_QTY' (expected '0')" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products as admin got $CV_HTTP_STATUS" $LINENO
CREATED_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --arg name "$FORBIDDEN_NEW_NAME" '[.[] | select(.name == $name)] | length')"
[ "$CREATED_COUNT" = "0" ] || cv_fail "security violation: customer was able to create product '$FORBIDDEN_NEW_NAME'" $LINENO

# Cleanup
cv_step Cleanup "delete the admin-seeded product and any unexpectedly created product" $LINENO
if [ -n "$PROD_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PROD_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
  [ "$CV_HTTP_STATUS" = "204" ] || cv_fail "cleanup failed to delete product ${PROD_ID}: HTTP $CV_HTTP_STATUS" $LINENO
fi
if [ -n "$UNEXPECTED_PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${UNEXPECTED_PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}" || true
fi
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_7"
