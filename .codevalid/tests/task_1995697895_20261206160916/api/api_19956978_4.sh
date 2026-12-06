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
cv_step Given "prepare unsupported DELETE request against /health" $LINENO

# When
cv_step When "send DELETE request to /health" $LINENO
cv_http DELETE /health
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify unsupported method on /health returns an error in standard format" $LINENO
if [ "$RESP_STATUS" != "404" ] && [ "$RESP_STATUS" != "405" ]; then
  cv_fail "expected HTTP 404 or 405 for DELETE /health got $RESP_STATUS: $RESP_BODY" $LINENO
fi
assert_standard_error_json "$RESP_BODY" $LINENO

# Cleanup
cv_step Cleanup "no state created by unsupported method request" $LINENO
echo "CODEVALID_TEST_ASSERTION_OK:api_19956978_4"
