# Tests

This folder is intended to contain all test-related files for the project. Below are the recommended subfolders and their purposes:

## Integration Tests
- Scripts to test the integration between different services (e.g., Ingest Gateway, Stream Processor, CDN Edge Cache).
- Ensure that services work together as expected.

## Load Testing
- Scripts to simulate high load scenarios.
- Measure the performance and scalability of the system under stress.

## Unit Tests
- Add unit tests for individual components of each service.
- Ensure that each function or module behaves as expected.

## End-to-End Tests
- Scripts to test the entire workflow from video ingestion to delivery.
- Validate the complete user journey.

---

**Note:** Populate this folder with appropriate test scripts and frameworks (e.g., Jest, Mocha, Locust, etc.) based on the language and requirements of each service.