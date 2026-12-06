#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"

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
cv_step Given "prepare a malformed JSON request body for POST /auth/login" $LINENO
MALFORMED_JSON='{"email": "user@example.com", "password":'

# When
cv_step When "send malformed JSON body to POST /auth/login" $LINENO
cv_http POST /auth/login "$MALFORMED_JSON"
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"
RESP_HEADERS_FILE="$CV_HTTP_HEADERS_FILE"

# Then
cv_step Then "verify malformed JSON is rejected with 400 and standard JSON error format" $LINENO
[ "$RESP_STATUS" = "400" ] || cv_fail "expected HTTP 400 for malformed JSON got $RESP_STATUS: $RESP_BODY" $LINENO

grep -qi '^content-type:.*application/json' "$RESP_HEADERS_FILE" \
  || cv_fail "expected application/json Content-Type header for malformed JSON error" $LINENO

if printf '%s' "$RESP_BODY" | grep -qiE '<html|<!doctype|at JSON\.parse'; then
  cv_fail "expected standard JSON error instead of raw parser/framework error page: $RESP_BODY" $LINENO
fi

assert_standard_error_json "$RESP_BODY" $LINENO

# Cleanup
cv_step Cleanup "no state created by rejected malformed JSON request" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_19956978_5"
