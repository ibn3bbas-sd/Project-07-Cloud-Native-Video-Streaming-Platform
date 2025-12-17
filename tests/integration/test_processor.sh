#!/bin/bash

# Integration test for the stream processor service
# This script assumes the stream processor service is running locally or in a test environment.

set -e

# Define test variables
STREAM_PROCESSOR_URL="http://localhost:8081"

# Test processing a stream segment
response=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$STREAM_PROCESSOR_URL/process" -H "Content-Type: application/json" -d '{"stream_id": "test-stream", "segment": "test-segment"}')
if [ "$response" -ne 200 ]; then
  echo "Failed to process stream segment. HTTP status: $response"
  exit 1
fi

echo "Stream processor integration test passed."
