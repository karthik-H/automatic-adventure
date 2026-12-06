#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
CASE_SUFFIX="$(date +%s%N)_$$"

assert_standard_error_json() {
  local body="$1"
  local line="$2"
  printf '%s' "$body" | jq -e 'type == "object" and keys == ["error"]' >/dev/null 2>&1 \
    || cv_fail "expected JSON object with single top-level key 'error' got: $body" "$line"
  printf '%s' "$body" | jq -e '.error | type == "object" and keys == ["code", "message"]' >/dev/null 2>&1 \
    || cv_fail "expected .error object with keys 'code' and 'message' got: $body" "$line"
  printf '%s' "$body" | jq -e '(.error.code | type == "string" and length > 0) and (.error.message | type == "string" and length > 0)' >/dev/null 2>&1 \
    || cv_fail "expected non-empty string .error.code and .error.message got: $body" "$line"
}

# Given
cv_step Given "prepare an unknown path that the API does not offer" $LINENO
UNKNOWN_PATH="/nonexistent-route-${CASE_SUFFIX}"

# When
cv_step When "request the unknown path with GET" $LINENO
cv_http GET "$UNKNOWN_PATH"
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify unknown path returns 404 with standard error format" $LINENO
[ "$RESP_STATUS" = "404" ] || cv_fail "expected HTTP 404 for unknown path $UNKNOWN_PATH got $RESP_STATUS: $RESP_BODY" $LINENO
assert_standard_error_json "$RESP_BODY" $LINENO

# Cleanup
cv_step Cleanup "no state created by unknown path request" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_19956978_3"
