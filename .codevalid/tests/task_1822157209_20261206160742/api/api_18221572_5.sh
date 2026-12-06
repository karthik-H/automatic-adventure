#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@example.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin-test-password-123}"
CASE_SUFFIX="$(date +%s%N)_$$"
VISITOR_NAME="RoleEscalator ${CASE_SUFFIX}"
VISITOR_EMAIL="escalate_${CASE_SUFFIX}@example.com"
VISITOR_PASSWORD="EscalatePass123_${CASE_SUFFIX}"
FORBIDDEN_PRODUCT_NAME="EscalatedProd_${CASE_SUFFIX}"
ADMIN_TOKEN=""
UNEXPECTED_PRODUCT_ID=""

# Given
cv_step Given "sign in as admin for verification and prepare registration payload requesting ADMIN role" $LINENO
cv_prereq "sign in as seeded admin to verify no product is created" $LINENO
ADMIN_LOGIN_PAYLOAD="$(jq -n --arg email "$ADMIN_EMAIL" --arg password "$ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ADMIN_LOGIN_PAYLOAD"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "prerequisite admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "prerequisite admin login returned empty token" $LINENO

REG_PAYLOAD="$(jq -n \
  --arg name "$VISITOR_NAME" \
  --arg email "$VISITOR_EMAIL" \
  --arg password "$VISITOR_PASSWORD" \
  '{name: $name, email: $email, password: $password, role: "ADMIN"}')"

# When
cv_step When "anonymous visitor registers while supplying role ADMIN in the request body" $LINENO
cv_http POST /auth/register "$REG_PAYLOAD"
REG_STATUS="$CV_HTTP_STATUS"
REG_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify created account has CUSTOMER role and is refused an admin-only action" $LINENO
[ "$REG_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /auth/register got $REG_STATUS: $REG_BODY" $LINENO

VISITOR_TOKEN="$(printf '%s' "$REG_BODY" | jq -r '.token // empty')"
VISITOR_ROLE="$(printf '%s' "$REG_BODY" | jq -r '.user.role // empty')"
[ -n "$VISITOR_TOKEN" ] || cv_fail "expected non-empty token from registration" $LINENO
[ "$VISITOR_ROLE" = "CUSTOMER" ] || cv_fail "security violation: expected registered role 'CUSTOMER' despite role=ADMIN in request, got '$VISITOR_ROLE'" $LINENO

PROD_PAYLOAD="$(jq -n \
  --arg name "$FORBIDDEN_PRODUCT_NAME" \
  --arg description "Should never be created by registered visitor" \
  '{name: $name, description: $description}')"
cv_http POST /products "$PROD_PAYLOAD" -H "Authorization: Bearer ${VISITOR_TOKEN}"
ADMIN_ACTION_STATUS="$CV_HTTP_STATUS"
ADMIN_ACTION_BODY="$CV_HTTP_BODY"

if [ "$ADMIN_ACTION_STATUS" = "200" ] || [ "$ADMIN_ACTION_STATUS" = "201" ]; then
  UNEXPECTED_PRODUCT_ID="$(printf '%s' "$ADMIN_ACTION_BODY" | jq -r '.id // empty' 2>/dev/null || true)"
  cv_fail "security violation: user who registered with role=ADMIN was allowed to create a product (HTTP $ADMIN_ACTION_STATUS)" $LINENO
fi
[ "$ADMIN_ACTION_STATUS" = "403" ] || cv_fail "expected HTTP 403 when newly registered user attempts admin-only POST /products, got $ADMIN_ACTION_STATUS: $ADMIN_ACTION_BODY" $LINENO

cv_http GET /products "" -H "Authorization: Bearer ${ADMIN_TOKEN}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products as admin, got $CV_HTTP_STATUS" $LINENO
FOUND_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq --arg name "$FORBIDDEN_PRODUCT_NAME" '[.[] | select(.name == $name)] | length')"
[ "$FOUND_COUNT" = "0" ] || cv_fail "security violation: product '$FORBIDDEN_PRODUCT_NAME' was created by non-admin registrant" $LINENO

# Cleanup
cv_step Cleanup "remove any unexpectedly created product if present" $LINENO
if [ -n "$UNEXPECTED_PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${UNEXPECTED_PRODUCT_ID}" "" -H "Authorization: Bearer ${ADMIN_TOKEN}" || true
fi
echo "CODEVALID_TEST_ASSERTION_OK:api_18221572_5"
