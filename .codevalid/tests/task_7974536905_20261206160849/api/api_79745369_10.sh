#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Buyer Spoof Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for buyer attribution security test ${CASE_SUFFIX}"
CUST_A_NAME="Attacker A ${CASE_SUFFIX}"
CUST_A_EMAIL="spoofa_${CASE_SUFFIX}@example.com"
CUST_A_PASSWORD="PasswordA123_${CASE_SUFFIX}"
CUST_B_NAME="Victim B ${CASE_SUFFIX}"
CUST_B_EMAIL="spoofb_${CASE_SUFFIX}@example.com"
CUST_B_PASSWORD="PasswordB123_${CASE_SUFFIX}"
PRODUCT_ID=""
PURCHASE_RECORDED="0"

# Given
cv_step Given "create a stocked product and register customer A (caller) and customer B (named target)" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 10 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer A and customer B" $LINENO
REG_A_PAYLOAD="$(jq -n --arg name "$CUST_A_NAME" --arg email "$CUST_A_EMAIL" --arg password "$CUST_A_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_A_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer A got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_A_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_A_TOKEN" ] || cv_fail "expected customer A token" $LINENO
[ -n "$CUST_A_ID" ] || cv_fail "expected customer A id" $LINENO

REG_B_PAYLOAD="$(jq -n --arg name "$CUST_B_NAME" --arg email "$CUST_B_EMAIL" --arg password "$CUST_B_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_B_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer B got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_B_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_B_TOKEN" ] || cv_fail "expected customer B token" $LINENO
[ -n "$CUST_B_ID" ] || cv_fail "expected customer B id" $LINENO

SPOOF_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" --argjson userId "$CUST_B_ID" \
  '{productId: $productId, quantity: 2, userId: $userId}')"

# When
cv_step When "customer A submits POST /purchases naming customer B in userId" $LINENO
cv_http POST /purchases "$SPOOF_PAYLOAD" -H "Authorization: Bearer ${CUST_A_TOKEN}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify no purchase is attributed to customer B and any recorded purchase belongs to customer A" $LINENO
case "$BUY_STATUS" in
  200|201)
    PURCHASE_RECORDED="1"
    RECORDED_UID="$(printf '%s' "$BUY_BODY" | jq -r '.userId // empty')"
    [ "$RECORDED_UID" = "$CUST_A_ID" ] || cv_fail "security violation: purchase recorded with userId '$RECORDED_UID' instead of caller customer A '$CUST_A_ID': $BUY_BODY" $LINENO
    ;;
  400|403|422)
    ;;
  *)
    cv_fail "unexpected HTTP status $BUY_STATUS from POST /purchases with spoofed userId: $BUY_BODY" $LINENO
    ;;
esac

cv_http GET /purchases "" -H "Authorization: Bearer ${CUST_B_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from customer B GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
B_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$B_COUNT" = "0" ] || cv_fail "security violation: customer B has $B_COUNT purchase(s) attributed from customer A's spoofed request: $CV_HTTP_BODY" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_PURCHASES="$CV_HTTP_BODY"

B_PRODUCT_COUNT="$(printf '%s' "$ADMIN_PURCHASES" | jq --argjson pid "$PRODUCT_ID" --argjson uid "$CUST_B_ID" \
  '[.[] | select(.productId == $pid and .userId == $uid)] | length')"
[ "$B_PRODUCT_COUNT" = "0" ] || cv_fail "security violation: admin sees purchase for product ${PRODUCT_ID} attributed to customer B (${CUST_B_ID}): $ADMIN_PURCHASES" $LINENO

if [ "$PURCHASE_RECORDED" = "1" ]; then
  A_PRODUCT_COUNT="$(printf '%s' "$ADMIN_PURCHASES" | jq --argjson pid "$PRODUCT_ID" --argjson uid "$CUST_A_ID" \
    '[.[] | select(.productId == $pid and .userId == $uid and .quantity == 2)] | length')"
  [ "$A_PRODUCT_COUNT" = "1" ] || cv_fail "expected recorded purchase for product ${PRODUCT_ID} to belong to customer A (${CUST_A_ID}), got: $ADMIN_PURCHASES" $LINENO
fi

# Cleanup
cv_step Cleanup "delete product if unpurchased; otherwise purchased product cannot be deleted via API by design" $LINENO
if [ "$PURCHASE_RECORDED" = "0" ] && [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_10"
