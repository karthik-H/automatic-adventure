#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"

CASE_SUFFIX="$(date +%s%N)_$$"
PRODUCT_NAME="Concurrent Queue Item ${CASE_SUFFIX}"
PRODUCT_DESC="Product for simultaneous within-stock purchases test ${CASE_SUFFIX}"
WORK_DIR="$(mktemp -d)"

# Given
cv_step Given "create a product with 10 units in stock and register 5 customers" $LINENO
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

cv_prereq "register 5 distinct customers" $LINENO
CUST_TOKENS=()
CUST_IDS=()
for i in 1 2 3 4 5; do
  REG_PAYLOAD="$(jq -n \
    --arg name "Queue Buyer ${i} ${CASE_SUFFIX}" \
    --arg email "qbuyer_${i}_${CASE_SUFFIX}@example.com" \
    --arg password "Password${i}123_${CASE_SUFFIX}" \
    '{name: $name, email: $email, password: $password}')"
  cv_http POST /auth/register "$REG_PAYLOAD"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "expected HTTP 201 registering customer ${i} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  TOK="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  UID_VAL="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
  [ -n "$TOK" ] || cv_fail "expected non-empty token for customer ${i}" $LINENO
  [ -n "$UID_VAL" ] || cv_fail "expected user id for customer ${i}" $LINENO
  CUST_TOKENS+=("$TOK")
  CUST_IDS+=("$UID_VAL")
done

BUY_PAYLOAD="$(jq -n --argjson productId "$PRODUCT_ID" '{productId: $productId, quantity: 1}')"

# When
cv_step When "five customers each simultaneously purchase 1 unit of the product" $LINENO
PIDS=()
for idx in 0 1 2 3 4; do
  NUM=$((idx + 1))
  TOK="${CUST_TOKENS[$idx]}"
  (
    export TMPDIR="${WORK_DIR}/w${NUM}"
    mkdir -p "$TMPDIR"
    cv_http POST /purchases "$BUY_PAYLOAD" -H "Authorization: Bearer ${TOK}" > "${WORK_DIR}/w${NUM}/log"
    printf '%s' "$CV_HTTP_STATUS" > "${WORK_DIR}/w${NUM}/status"
    printf '%s' "$CV_HTTP_BODY" > "${WORK_DIR}/w${NUM}/body"
  ) &
  PIDS+=($!)
done

for pid in "${PIDS[@]}"; do
  wait "$pid" || true
done

for i in 1 2 3 4 5; do
  cat "${WORK_DIR}/w${i}/log"
done

# Then
cv_step Then "verify all five simultaneous purchases succeeded without errors and final stock is 5" $LINENO
for i in 1 2 3 4 5; do
  ST="$(cat "${WORK_DIR}/w${i}/status")"
  BD="$(cat "${WORK_DIR}/w${i}/body")"
  [ "$ST" = "201" ] || cv_fail "expected HTTP 201 for simultaneous purchase ${i} got $ST: $BD" $LINENO
done

cv_http GET "/products/${PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
FINAL_STOCK="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$FINAL_STOCK" = "5" ] || cv_fail "expected final stock 5 after 5 purchases of 1 from 10, got '$FINAL_STOCK'" $LINENO

cv_http GET /purchases "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /purchases got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PURCHASES_BODY="$CV_HTTP_BODY"

RECORDED_COUNT="$(printf '%s' "$PURCHASES_BODY" | jq --argjson pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$RECORDED_COUNT" = "5" ] || cv_fail "expected 5 purchases recorded for product ${PRODUCT_ID}, got $RECORDED_COUNT: $PURCHASES_BODY" $LINENO

for idx in 0 1 2 3 4; do
  UID_VAL="${CUST_IDS[$idx]}"
  MATCH="$(printf '%s' "$PURCHASES_BODY" | jq --argjson pid "$PRODUCT_ID" --argjson uid "$UID_VAL" \
    '[.[] | select(.productId == $pid and .userId == $uid and .quantity == 1)] | length')"
  [ "$MATCH" = "1" ] || cv_fail "expected 1 recorded purchase of quantity 1 for customer ${UID_VAL}, got $MATCH" $LINENO
done

# Cleanup
cv_step Cleanup "remove temporary worker directory; purchased product cannot be deleted via API by design" $LINENO
rm -rf "$WORK_DIR"

echo "CODEVALID_TEST_ASSERTION_OK:api_79745369_7"
