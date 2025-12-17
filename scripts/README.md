# Automation Scripts

This directory contains scripts to automate deployment, testing, and management.

## Available Scripts

### Setup
- `setup-all.sh` - Complete platform setup (recommended)
- `setup-monitoring.sh` - Install monitoring stack

### Build & Deploy
- `build-images.sh` - Build and push Docker images
- `deploy-services.sh` - Deploy all services

### Testing
- `test-services.sh` - Test all service endpoints
- `simulate-failures.sh` - Simulate failure scenarios

### Maintenance
- `cleanup.sh` - Remove all resources

## Usage

```bash
chmod +x scripts/*.sh
./scripts/setup-all.sh
```