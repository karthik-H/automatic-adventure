#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Admin List Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for admin purchase visibility test ${CASE_SUFFIX}"
CUST_A_NAME="Customer A ${CASE_SUFFIX}"
CUST_A_EMAIL="custa_${CASE_SUFFIX}@example.com"
CUST_A_PASSWORD="PasswordA123_${CASE_SUFFIX}"
CUST_B_NAME="Customer B ${CASE_SUFFIX}"
CUST_B_EMAIL="custb_${CASE_SUFFIX}@example.com"
CUST_B_PASSWORD="PasswordB123_${CASE_SUFFIX}"

# Given
cv_step Given "create a stocked product and record purchases from customer A and customer B" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 20 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":20}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer A and make a purchase" $LINENO
REG_A_PAYLOAD="$(jq -n --arg name "$CUST_A_NAME" --arg email "$CUST_A_EMAIL" --arg password "$CUST_A_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_A_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer A got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_A_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_A_TOKEN" ] || cv_fail "expected non-empty token for customer A" $LINENO
[ -n "$CUST_A_ID" ] || cv_fail "expected user id for customer A" $LINENO

BUY_A_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 2}')"
cv_http POST /purchases "$BUY_A_PAYLOAD" -H "Authorization: Bearer ${CUST_A_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 for customer A purchase got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PURCHASE_A_ID" ] || cv_fail "expected purchase A id" $LINENO

cv_prereq "register customer B and make a purchase" $LINENO
REG_B_PAYLOAD="$(jq -n --arg name "$CUST_B_NAME" --arg email "$CUST_B_EMAIL" --arg password "$CUST_B_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_B_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer B got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_B_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_B_TOKEN" ] || cv_fail "expected non-empty token for customer B" $LINENO
[ -n "$CUST_B_ID" ] || cv_fail "expected user id for customer B" $LINENO

BUY_B_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 4}')"
cv_http POST /purchases "$BUY_B_PAYLOAD" -H "Authorization: Bearer ${CUST_B_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 for customer B purchase got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PURCHASE_B_ID" ] || cv_fail "expected purchase B id" $LINENO

# When
cv_step When "admin lists all purchases via GET /purchases" $LINENO
cv_http GET /purchases "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify admin receives both customer A's and customer B's purchases" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /purchases got $LIST_STATUS: $LIST_BODY" $LINENO

IS_ARRAY="$(printf '%s' "$LIST_BODY" | jq 'type == "array"')"
[ "$IS_ARRAY" = "true" ] || cv_fail "expected JSON array from GET /purchases, got: $LIST_BODY" $LINENO

FOUND_A="$(printf '%s' "$LIST_BODY" | jq --argjson id "$PURCHASE_A_ID" --argjson uid "$CUST_A_ID" --argjson pid "$PRODUCT_ID" \
  '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 2)] | length')"
[ "$FOUND_A" = "1" ] || cv_fail "expected customer A purchase (id=${PURCHASE_A_ID}) in admin GET /purchases, got: $LIST_BODY" $LINENO

FOUND_B="$(printf '%s' "$LIST_BODY" | jq --argjson id "$PURCHASE_B_ID" --argjson uid "$CUST_B_ID" --argjson pid "$PRODUCT_ID" \
  '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 4)] | length')"
[ "$FOUND_B" = "1" ] || cv_fail "expected customer B purchase (id=${PURCHASE_B_ID}) in admin GET /purchases, got: $LIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "purchased product cannot be deleted via API by design; unique suffix isolates test data" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_11"
