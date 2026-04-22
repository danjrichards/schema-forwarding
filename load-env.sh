#!/bin/bash
# Helper script to export environment variables from .env file
# Usage: source load-env.sh

if [ ! -f .env ]; then
    echo "Error: .env file not found!"
    echo "Please copy .env.example to .env and configure your credentials:"
    echo "  cp .env.example .env"
    exit 1
fi

# Export all variables from .env file
set -a
source .env
set +a

echo "✓ Environment variables loaded from .env"
echo "  CC_SR_ENDPOINT: ${CC_SR_ENDPOINT}"
echo "  CC_SR_API_KEY: ${CC_SR_API_KEY:0:8}..."
echo "  REMOTE_CONTEXT_PREFIX: ${REMOTE_CONTEXT_PREFIX}"
