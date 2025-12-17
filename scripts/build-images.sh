# scripts/build-images.sh
#!/bin/bash

set -e

REGISTRY=${REGISTRY:-"your-registry.io"}
VERSION=${VERSION:-"latest"}

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}Building Docker Images${NC}"
echo "Registry: $REGISTRY"
echo "Version: $VERSION"
echo ""

# Build Ingest Gateway
echo -e "${YELLOW}Building Ingest Gateway (Node.js)...${NC}"
cd services/ingest-gateway
docker build -t $REGISTRY/ingest-gateway:$VERSION .
docker tag $REGISTRY/ingest-gateway:$VERSION $REGISTRY/ingest-gateway:latest
cd ../..

# Build Stream Processor
echo -e "${YELLOW}Building Stream Processor (Go)...${NC}"
cd services/stream-processor
docker build -t $REGISTRY/stream-processor:$VERSION .
docker tag $REGISTRY/stream-processor:$VERSION $REGISTRY/stream-processor:latest
cd ../..

# Build CDN Edge Cache
echo -e "${YELLOW}Building CDN Edge Cache (Python)...${NC}"
cd services/cdn-edge-cache
docker build -t $REGISTRY/cdn-edge-cache:$VERSION .
docker tag $REGISTRY/cdn-edge-cache:$VERSION $REGISTRY/cdn-edge-cache:latest
cd ../..

echo ""
echo -e "${GREEN}✓ All images built successfully${NC}"
echo ""

read -p "Push images to registry? (y/n): " PUSH_IMAGES
if [ "$PUSH_IMAGES" = "y" ]; then
    echo -e "${YELLOW}Pushing images...${NC}"
    
    docker push $REGISTRY/ingest-gateway:$VERSION
    docker push $REGISTRY/ingest-gateway:latest
    
    docker push $REGISTRY/stream-processor:$VERSION
    docker push $REGISTRY/stream-processor:latest
    
    docker push $REGISTRY/cdn-edge-cache:$VERSION
    docker push $REGISTRY/cdn-edge-cache:latest
    
    echo -e "${GREEN}✓ All images pushed${NC}"
fi