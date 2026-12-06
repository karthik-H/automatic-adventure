#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"

# Given
cv_step Given "prepare unauthenticated health check request with no credentials" $LINENO

# When
cv_step When "unauthenticated client requests GET /health" $LINENO
cv_http GET /health
HEALTH_STATUS="$CV_HTTP_STATUS"
HEALTH_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify health check succeeds with 200 and reports status ok" $LINENO
[ "$HEALTH_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /health got $HEALTH_STATUS: $HEALTH_BODY" $LINENO

printf '%s' "$HEALTH_BODY" | jq -e 'type == "object"' >/dev/null 2>&1 \
  || cv_fail "expected JSON object from GET /health got: $HEALTH_BODY" $LINENO

STATUS_VAL="$(printf '%s' "$HEALTH_BODY" | jq -r '.status // empty')"
[ "$STATUS_VAL" = "ok" ] || cv_fail "expected .status to be 'ok' got '$STATUS_VAL': $HEALTH_BODY" $LINENO

# Cleanup
cv_step Cleanup "no state created by health check request" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_19956978_1"
