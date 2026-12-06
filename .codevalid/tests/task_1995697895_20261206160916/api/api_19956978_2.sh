#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
CASE_SUFFIX="$(date +%s%N)_$$"

# Given
cv_step Given "prepare invalid and expired sign-in tokens" $LINENO
INVALID_TOKEN="invalid-token-${CASE_SUFFIX}"
EXPIRED_TOKEN="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxIiwicm9sZSI6IkNVU1RPTUVSIiwiZXhwIjoxfQ.invalidsignature"

# When
cv_step When "request GET /health with invalid and expired bearer tokens" $LINENO
cv_http GET /health "" -H "Authorization: Bearer ${INVALID_TOKEN}"
INVALID_STATUS="$CV_HTTP_STATUS"
INVALID_BODY="$CV_HTTP_BODY"

cv_http GET /health "" -H "Authorization: Bearer ${EXPIRED_TOKEN}"
EXPIRED_STATUS="$CV_HTTP_STATUS"
EXPIRED_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify health check succeeds with status ok and no authentication error" $LINENO
[ "$INVALID_STATUS" = "200" ] || cv_fail "expected HTTP 200 for GET /health with invalid token got $INVALID_STATUS: $INVALID_BODY" $LINENO
printf '%s' "$INVALID_BODY" | jq -e 'type == "object" and .status == "ok" and (has("error") | not)' >/dev/null 2>&1 \
  || cv_fail "expected {\"status\":\"ok\"} with no error for invalid token got: $INVALID_BODY" $LINENO

[ "$EXPIRED_STATUS" = "200" ] || cv_fail "expected HTTP 200 for GET /health with expired token got $EXPIRED_STATUS: $EXPIRED_BODY" $LINENO
printf '%s' "$EXPIRED_BODY" | jq -e 'type == "object" and .status == "ok" and (has("error") | not)' >/dev/null 2>&1 \
  || cv_fail "expected {\"status\":\"ok\"} with no error for expired token got: $EXPIRED_BODY" $LINENO

# Cleanup
cv_step Cleanup "no state created by health check requests" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_19956978_2"
