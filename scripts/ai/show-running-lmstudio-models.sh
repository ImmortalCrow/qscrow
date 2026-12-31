#!/usr/bin/env bash
set -euo pipefail

endpoint="${1:-http://localhost:1234}"
endpoint="${endpoint%/}"

# Query LM Studio OpenAI-compatible /v1/models endpoint with a short timeout
response=$(curl -s --connect-timeout 0.4 -m 1 "${endpoint}/v1/models" 2>/dev/null || true)

if [ -n "$response" ]; then
    echo "$response" | jq -c '[.data[].id] // []' 2>/dev/null || echo "[]"
else
    echo "[]"
fi
