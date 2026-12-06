#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Race Oversell Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for simultaneous oversell protection test ${CASE_SUFFIX}"
CUST1_NAME="Racer One ${CASE_SUFFIX}"
CUST1_EMAIL="racer1_${CASE_SUFFIX}@example.com"
CUST1_PASSWORD="Password1_${CASE_SUFFIX}"
CUST2_NAME="Racer Two ${CASE_SUFFIX}"
CUST2_EMAIL="racer2_${CASE_SUFFIX}@example.com"
CUST2_PASSWORD="Password2_${CASE_SUFFIX}"
WORK_DIR="$(mktemp -d)"

# Given
cv_step Given "create a product with 5 units in stock and register two customers" $LINENO
cv_prereq "authenticate seeded admin user" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "expected non-empty admin token" $LINENO

cv_prereq "create product and restock to 5 units" $LINENO
PROD_PAYLOAD="$(jq -n --arg name "$PRODUCT_NAME" --arg description "$PRODUCT_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id" $LINENO

cv_http POST "/products/${PRODUCT_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 restocking product got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer 1 and customer 2" $LINENO
REG1_PAYLOAD="$(jq -n --arg name "$CUST1_NAME" --arg email "$CUST1_EMAIL" --arg password "$CUST1_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG1_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer 1 got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST1_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST1_TOKEN" ] || cv_fail "expected customer 1 token" $LINENO

REG2_PAYLOAD="$(jq -n --arg name "$CUST2_NAME" --arg email "$CUST2_EMAIL" --arg password "$CUST2_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG2_PAYLOAD"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer 2 got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST2_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST2_TOKEN" ] || cv_fail "expected customer 2 token" $LINENO

BUY_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 3}')"

# When
cv_step When "two customers simultaneously attempt to purchase 3 units each from 5 units in stock" $LINENO
(
  export TMPDIR="${WORK_DIR}/w1"
  mkdir -p "$TMPDIR"
  cv_http POST /purchases "$BUY_PAYLOAD" -H "Authorization: Bearer ${CUST1_TOKEN}" > "${WORK_DIR}/w1/log"
  printf '%s' "$CV_HTTP_STATUS" > "${WORK_DIR}/w1/status"
  printf '%s' "$CV_HTTP_BODY" > "${WORK_DIR}/w1/body"
) &
PID1=$!

(
  export TMPDIR="${WORK_DIR}/w2"
  mkdir -p "$TMPDIR"
  cv_http POST /purchases "$BUY_PAYLOAD" -H "Authorization: Bearer ${CUST2_TOKEN}" > "${WORK_DIR}/w2/log"
  printf '%s' "$CV_HTTP_STATUS" > "${WORK_DIR}/w2/status"
  printf '%s' "$CV_HTTP_BODY" > "${WORK_DIR}/w2/body"
) &
PID2=$!

wait "$PID1" || true
wait "$PID2" || true

cat "${WORK_DIR}/w1/log"
cat "${WORK_DIR}/w2/log"

STATUS1="$(cat "${WORK_DIR}/w1/status")"
BODY1="$(cat "${WORK_DIR}/w1/body")"
STATUS2="$(cat "${WORK_DIR}/w2/status")"
BODY2="$(cat "${WORK_DIR}/w2/body")"

# Then
cv_step Then "verify exactly one purchase succeeded, the other got 409 INSUFFICIENT_STOCK, and final stock is 2" $LINENO
SUCCESS_COUNT=0
CONFLICT_COUNT=0
REJECTED_BODY=""

for idx in 1 2; do
  if [ "$idx" = "1" ]; then st="$STATUS1"; bd="$BODY1"; else st="$STATUS2"; bd="$BODY2"; fi
  if [ "$st" = "201" ]; then
    SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
  elif [ "$st" = "409" ]; then
    CONFLICT_COUNT=$((CONFLICT_COUNT + 1))
    REJECTED_BODY="$bd"
  else
    cv_fail "unexpected HTTP status $st during simultaneous purchase attempt ${idx}: $bd" $LINENO
  fi
done

[ "$SUCCESS_COUNT" = "1" ] || cv_fail "expected exactly 1 successful (201) purchase out of 2, got $SUCCESS_COUNT (statuses: $STATUS1, $STATUS2)" $LINENO
[ "$CONFLICT_COUNT" = "1" ] || cv_fail "expected exactly 1 rejected (409) purchase out of 2, got $CONFLICT_COUNT (statuses: $STATUS1, $STATUS2)" $LINENO

REJECT_CODE="$(printf '%s' "$REJECTED_BODY" | jq -r '.error.code // empty')"
[ "$REJECT_CODE" = "INSUFFICIENT_STOCK" ] || cv_fail "expected rejected purchase error.code 'INSUFFICIENT_STOCK' got '$REJECT_CODE' in: $REJECTED_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
FINAL_STOCK="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$FINAL_STOCK" = "2" ] || cv_fail "expected final stock 2 (5 - 3), got '$FINAL_STOCK'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
RECORDED_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$RECORDED_COUNT" = "1" ] || cv_fail "expected exactly 1 purchase recorded for product ${PRODUCT_ID}, got $RECORDED_COUNT: $CV_HTTP_BODY" $LINENO

RECORDED_QTY="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)][0].quantity')"
[ "$RECORDED_QTY" = "3" ] || cv_fail "expected recorded purchase quantity 3, got '$RECORDED_QTY'" $LINENO

RECORDED_UID="$(printf '%s' "$CV_HTTP_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)][0].userId')"
if [ "$RECORDED_UID" != "$CUST1_ID" ] && [ "$RECORDED_UID" != "$CUST2_ID" ]; then
  cv_fail "expected recorded purchase userId to be ${CUST1_ID} or ${CUST2_ID}, got '$RECORDED_UID'" $LINENO
fi

# Cleanup
cv_step Cleanup "remove temporary worker directory; purchased product cannot be deleted via API by design" $LINENO
rm -rf "$WORK_DIR"

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_6"
