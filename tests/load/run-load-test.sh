#!/bin/bash

# Load test script for the video streaming platform
# This script uses the load-test-config.yaml file to perform the load test.

set -e

CONFIG_FILE="load-test-config.yaml"

# Check if the configuration file exists
if [ ! -f "$CONFIG_FILE" ]; then
  echo "Configuration file $CONFIG_FILE not found."
  exit 1
fi

# Parse the configuration file
concurrent_users=$(grep 'concurrent_users' $CONFIG_FILE | awk '{print $2}')
duration=$(grep 'duration' $CONFIG_FILE | awk '{print $2}')

# Perform the load test for each endpoint
endpoints=$(grep -A 3 'endpoints:' $CONFIG_FILE | grep 'url:' | awk '{print $2}')
for endpoint in $endpoints; do
  echo "Starting load test for $endpoint with $concurrent_users users for $duration seconds."
  # Simulate load using a tool like Apache Benchmark or similar
  ab -n $((concurrent_users * duration)) -c $concurrent_users $endpoint
  echo "Load test completed for $endpoint."
done

echo "Load test completed for all endpoints."
