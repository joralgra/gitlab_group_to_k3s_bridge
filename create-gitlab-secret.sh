#!/bin/bash

# Script to create GitLab registry secret for Kubernetes
# This script reads from .env file and creates the necessary secret

set -e

# Source environment variables
if [ -f .env ]; then
    source .env
else
    echo "Error: .env file not found"
    exit 1
fi

# Check required variables
if [ -z "$GITLAB_TOKEN" ]; then
    echo "Error: GITLAB_TOKEN not set in .env file"
    exit 1
fi

if [ -z "$GITLAB_REGISTRY_URL" ]; then
    GITLAB_REGISTRY_URL="registry.gitlab.com"
    echo "Using default GitLab registry URL: $GITLAB_REGISTRY_URL"
fi

if [ -z "$GITLAB_USERNAME" ]; then
    GITLAB_USERNAME="gitlab-ci-token"
    echo "Using default GitLab username: $GITLAB_USERNAME"
fi

# Create the docker config JSON
DOCKER_CONFIG_JSON="{\"auths\":{\"$GITLAB_REGISTRY_URL\":{\"username\":\"$GITLAB_USERNAME\",\"password\":\"$GITLAB_TOKEN\"}}}"

# Base64 encode the config
BASE64_CONFIG=$(echo -n "$DOCKER_CONFIG_JSON" | base64 -w 0)

# Create the secret YAML with the encoded config
cat > k8s-jobs/gitlab-registry-secret.yaml << EOF
apiVersion: v1
kind: Secret
metadata:
  name: gitlab-group-secret
  namespace: ${FLEET_NAMESPACE:-default}
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: $BASE64_CONFIG
EOF

echo "GitLab registry secret generated successfully at k8s-jobs/gitlab-registry-secret.yaml"
echo "You can apply it with: kubectl apply -f k8s-jobs/gitlab-registry-secret.yaml"
