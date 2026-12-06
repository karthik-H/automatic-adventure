#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Scoped Purchase Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for customer purchase isolation test ${CASE_SUFFIX}"
CUST_A_NAME="Customer A ${CASE_SUFFIX}"
CUST_A_EMAIL="isola_${CASE_SUFFIX}@example.com"
CUST_A_PASSWORD="PasswordA123_${CASE_SUFFIX}"
CUST_B_NAME="Customer B ${CASE_SUFFIX}"
CUST_B_EMAIL="isolb_${CASE_SUFFIX}@example.com"
CUST_B_PASSWORD="PasswordB123_${CASE_SUFFIX}"

# Given
cv_step Given "create a stocked product and record purchases from both customer A and customer B" $LINENO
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
[ -n "$CUST_A_TOKEN" ] || cv_fail "expected customer A token" $LINENO
[ -n "$CUST_A_ID" ] || cv_fail "expected customer A id" $LINENO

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
[ -n "$CUST_B_TOKEN" ] || cv_fail "expected customer B token" $LINENO
[ -n "$CUST_B_ID" ] || cv_fail "expected customer B id" $LINENO

BUY_B_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 3}')"
cv_http POST /purchases "$BUY_B_PAYLOAD" -H "Authorization: Bearer ${CUST_B_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 for customer B purchase got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASE_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PURCHASE_B_ID" ] || cv_fail "expected purchase B id" $LINENO

# When
cv_step When "customer A views purchases via GET /purchases" $LINENO
cv_http GET /purchases "" -H "Authorization: Bearer ${CUST_A_TOKEN}"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify customer A receives only their own purchase and none of customer B's purchases" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from customer A GET /purchases got $LIST_STATUS: $LIST_BODY" $LINENO

IS_ARRAY="$(printf '%s' "$LIST_BODY" | jq 'type == "array"')"
[ "$IS_ARRAY" = "true" ] || cv_fail "expected JSON array from GET /purchases, got: $LIST_BODY" $LINENO

TOTAL_COUNT="$(printf '%s' "$LIST_BODY" | jq 'length')"
[ "$TOTAL_COUNT" = "1" ] || cv_fail "security violation: expected customer A to see only 1 purchase, got $TOTAL_COUNT: $LIST_BODY" $LINENO

FOUND_A="$(printf '%s' "$LIST_BODY" | jq --argjson id "$PURCHASE_A_ID" --argjson uid "$CUST_A_ID" \
  '[.[] | select(.id == $id and .userId == $uid)] | length')"
[ "$FOUND_A" = "1" ] || cv_fail "expected customer A's purchase (id=${PURCHASE_A_ID}) in response, got: $LIST_BODY" $LINENO

FOUND_B="$(printf '%s' "$LIST_BODY" | jq --argjson id "$PURCHASE_B_ID" --argjson uid "$CUST_B_ID" \
  '[.[] | select(.id == $id or .userId == $uid)] | length')"
[ "$FOUND_B" = "0" ] || cv_fail "security violation: customer B's purchase was exposed to customer A: $LIST_BODY" $LINENO

FOREIGN_COUNT="$(printf '%s' "$LIST_BODY" | jq --argjson uid "$CUST_A_ID" '[.[] | select(.userId != $uid)] | length')"
[ "$FOREIGN_COUNT" = "0" ] || cv_fail "security violation: purchases belonging to another user were returned to customer A: $LIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "purchased product cannot be deleted via API by design; unique suffix isolates test data" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_12"
