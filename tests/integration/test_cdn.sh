#!/bin/bash

# Integration test for the CDN edge cache service
# This script assumes the CDN edge cache service is running locally or in a test environment.

set -e

# Define test variables
CDN_EDGE_CACHE_URL="http://localhost:8082"

# Test retrieving cached content
response=$(curl -s -o /dev/null -w "%{http_code}" -X GET "$CDN_EDGE_CACHE_URL/cache/test-content")
if [ "$response" -ne 200 ]; then
  echo "Failed to retrieve cached content. HTTP status: $response"
  exit 1
fi

echo "CDN edge cache integration test passed."
