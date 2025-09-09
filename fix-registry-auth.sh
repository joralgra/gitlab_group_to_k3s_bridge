#!/bin/bash

# Script to fix GitLab registry authentication issues
# This script will help you choose between fixing registry URLs or updating tokens

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}=== GitLab Registry Authentication Fixer ===${NC}"
echo

# Check current configuration
echo -e "${YELLOW}Current Configuration:${NC}"
echo "GitLab API: $(grep GITLAB_API .env | cut -d'=' -f2)"
echo "GitLab Token: $(grep GITLAB_TOKEN .env | cut -d'=' -f2 | head -c 20)..."
echo "Registry URL: $(grep GITLAB_REGISTRY_URL .env | cut -d'=' -f2)"
echo

echo -e "${YELLOW}Current Images:${NC}"
cat gitlab-images.csv
echo

echo -e "${RED}Problem:${NC} Your token is for gitlab-cigip.alc.upv.es but images are from registry.gitlab.com"
echo

echo "Choose a solution:"
echo "1. Update image URLs to use your self-hosted GitLab registry (gitlab-cigip.alc.upv.es)"
echo "2. Get a GitLab.com token for registry.gitlab.com images"
echo "3. Create a temporary solution using current token"
echo

read -p "Enter your choice (1, 2, or 3): " -n 1 -r
echo

case $REPLY in
    1)
        echo -e "${YELLOW}→${NC} Updating image URLs to use self-hosted GitLab registry..."
        
        # Update the CSV file
        sed -i 's|registry.gitlab.com/c2net/|gitlab-cigip.alc.upv.es/c2net/|g' gitlab-images.csv
        
        # Update deployment files
        find k8s-jobs/ -name "*.yaml" -type f -exec sed -i 's|registry.gitlab.com/c2net/|gitlab-cigip.alc.upv.es/c2net/|g' {} \;
        
        # Update the registry URL in .env
        sed -i 's|GITLAB_REGISTRY_URL=registry.gitlab.com|GITLAB_REGISTRY_URL=gitlab-cigip.alc.upv.es|g' .env
        
        # Recreate the GitLab secret with correct registry
        echo -e "${YELLOW}→${NC} Recreating GitLab registry secret..."
        ./create-gitlab-secret.sh
        
        # Apply the updated secret
        kubectl delete secret gitlab-group-secret -n default --ignore-not-found
        kubectl apply -f k8s-jobs/gitlab-registry-secret.yaml
        
        echo -e "${GREEN}✓${NC} Updated all configurations to use self-hosted GitLab registry"
        echo -e "${GREEN}✓${NC} Updated GitLab registry secret"
        ;;
        
    2)
        echo -e "${YELLOW}→${NC} Instructions for getting a GitLab.com token:"
        echo
        echo "1. Go to: https://gitlab.com/-/profile/personal_access_tokens"
        echo "2. Create a new token with 'read_registry' scope"
        echo "3. Update your .env file with the new token:"
        echo "   GITLAB_TOKEN=your-new-gitlab-com-token"
        echo "4. Update the API URL:"
        echo "   GITLAB_API=https://gitlab.com/api/v4"
        echo "5. Run ./create-gitlab-secret.sh to recreate the secret"
        echo "6. Apply the new secret: kubectl apply -f k8s-jobs/gitlab-registry-secret.yaml"
        echo
        echo -e "${BLUE}Note:${NC} Make sure you have access to the c2net group on GitLab.com"
        ;;
        
    3)
        echo -e "${YELLOW}→${NC} Creating temporary workaround..."
        echo
        echo -e "${RED}Warning:${NC} This might not work if you don't have access to the images"
        echo "This will try to use your current token for GitLab.com registry"
        
        # Update only the registry URL but keep the current token
        sed -i 's|GITLAB_REGISTRY_URL=.*|GITLAB_REGISTRY_URL=registry.gitlab.com|g' .env
        
        # Recreate secret with current token but for gitlab.com registry
        ./create-gitlab-secret.sh
        
        # Apply the updated secret
        kubectl delete secret gitlab-group-secret -n default --ignore-not-found
        kubectl apply -f k8s-jobs/gitlab-registry-secret.yaml
        
        echo -e "${YELLOW}✓${NC} Created temporary solution - try pulling images now"
        ;;
        
    *)
        echo -e "${RED}✗${NC} Invalid choice. Exiting."
        exit 1
        ;;
esac

echo
echo -e "${BLUE}Next Steps:${NC}"
echo "1. Restart failed pods:"
echo "   kubectl delete pods --field-selector=status.phase=Failed -n default"
echo "   kubectl delete pods --field-selector=status.phase=Pending -n default"
echo
echo "2. Or restart the deployment:"
echo "   kubectl rollout restart deployment/c2net-sdk -n default"
echo
echo "3. Monitor the deployment:"
echo "   kubectl get pods -n default -w"
echo

echo -e "${GREEN}✓${NC} Registry authentication fix completed!"
