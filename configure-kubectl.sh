#!/bin/bash

# Kubectl configuration helper for Rancher clusters
# This script helps configure kubectl to connect to your Rancher-managed cluster

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}=== Kubectl Configuration Helper for Rancher ===${NC}"
echo

# Source environment variables if available
if [ -f .env ]; then
    source .env
    echo -e "${GREEN}✓${NC} Loaded environment variables from .env"
else
    echo -e "${YELLOW}⚠${NC} .env file not found, using defaults"
fi

echo
echo -e "${YELLOW}Current kubectl configuration status:${NC}"
if kubectl config current-context &>/dev/null; then
    echo -e "${GREEN}✓${NC} kubectl is configured"
    kubectl config get-contexts
else
    echo -e "${RED}✗${NC} kubectl is not configured or no current context"
fi

echo
echo -e "${BLUE}Choose your configuration method:${NC}"
echo "1. Download kubeconfig from Rancher UI (Recommended)"
echo "2. Install Rancher CLI and configure"
echo "3. Manual configuration with cluster details"
echo "4. Use local K3s/K8s cluster (if running locally)"
echo

read -p "Select option (1-4): " choice

case $choice in
    1)
        echo
        echo -e "${YELLOW}→${NC} Manual kubeconfig download from Rancher UI:"
        echo "1. Open your Rancher server: ${RANCHER_URL:-https://your-rancher-server.com}"
        echo "2. Navigate to 'Cluster Management'"
        echo "3. Find your cluster (likely named '${FLEET_CLUSTER_NAME:-local}')"
        echo "4. Click on the cluster name"
        echo "5. Click 'Download KubeConfig' button"
        echo "6. Save the file and run one of these commands:"
        echo
        echo "   # Option A: Replace existing config"
        echo "   mv ~/Downloads/kubeconfig ~/.kube/config"
        echo
        echo "   # Option B: Merge with existing config"
        echo "   KUBECONFIG=~/.kube/config:~/Downloads/kubeconfig kubectl config view --merge --flatten > ~/.kube/config.new"
        echo "   mv ~/.kube/config.new ~/.kube/config"
        echo
        echo "7. Test the connection:"
        echo "   kubectl cluster-info"
        ;;
    
    2)
        echo
        echo -e "${YELLOW}→${NC} Installing Rancher CLI..."
        
        # Detect OS
        OS=$(uname -s | tr '[:upper:]' '[:lower:]')
        ARCH=$(uname -m)
        
        case $ARCH in
            x86_64) ARCH="amd64" ;;
            aarch64) ARCH="arm64" ;;
        esac
        
        RANCHER_CLI_VERSION="v2.7.0"  # Update this to latest version
        DOWNLOAD_URL="https://github.com/rancher/cli/releases/download/${RANCHER_CLI_VERSION}/rancher-${OS}-${ARCH}-${RANCHER_CLI_VERSION}.tar.gz"
        
        echo "Downloading Rancher CLI for ${OS}-${ARCH}..."
        curl -L "$DOWNLOAD_URL" | tar -xzf - -C /tmp/
        
        sudo mv "/tmp/rancher-${RANCHER_CLI_VERSION}/rancher" /usr/local/bin/
        chmod +x /usr/local/bin/rancher
        
        echo -e "${GREEN}✓${NC} Rancher CLI installed"
        echo
        echo "Now configure it:"
        echo "1. rancher login ${RANCHER_URL:-https://your-rancher-server.com}"
        echo "2. Follow the prompts to enter your credentials"
        echo "3. rancher kubectl config current-context"
        ;;
    
    3)
        echo
        echo -e "${YELLOW}→${NC} Manual configuration requires cluster details."
        echo "You'll need to get these from your Rancher server:"
        echo
        read -p "Cluster API server URL (e.g., https://rancher-server.com:6443): " CLUSTER_SERVER
        read -p "Cluster name: " CLUSTER_NAME
        read -p "User token (from Rancher): " USER_TOKEN
        
        if [ -n "$CLUSTER_SERVER" ] && [ -n "$CLUSTER_NAME" ] && [ -n "$USER_TOKEN" ]; then
            kubectl config set-cluster "$CLUSTER_NAME" --server="$CLUSTER_SERVER" --insecure-skip-tls-verify=true
            kubectl config set-credentials "user-$CLUSTER_NAME" --token="$USER_TOKEN"
            kubectl config set-context "$CLUSTER_NAME" --cluster="$CLUSTER_NAME" --user="user-$CLUSTER_NAME"
            kubectl config use-context "$CLUSTER_NAME"
            
            echo -e "${GREEN}✓${NC} kubectl configured manually"
            echo "Testing connection..."
            kubectl cluster-info
        else
            echo -e "${RED}✗${NC} Missing required information"
        fi
        ;;
    
    4)
        echo
        echo -e "${YELLOW}→${NC} Configuring for local K3s/K8s cluster..."
        
        # Check for K3s
        if [ -f "/etc/rancher/k3s/k3s.yaml" ]; then
            echo "Found K3s configuration"
            mkdir -p ~/.kube
            sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
            sudo chown $USER:$USER ~/.kube/config
            chmod 600 ~/.kube/config
            echo -e "${GREEN}✓${NC} K3s kubeconfig copied"
        
        # Check for K8s
        elif [ -f "/etc/kubernetes/admin.conf" ]; then
            echo "Found K8s configuration"
            mkdir -p ~/.kube
            sudo cp /etc/kubernetes/admin.conf ~/.kube/config
            sudo chown $USER:$USER ~/.kube/config
            chmod 600 ~/.kube/config
            echo -e "${GREEN}✓${NC} K8s kubeconfig copied"
        
        else
            echo -e "${RED}✗${NC} No local cluster configuration found"
            echo "Make sure K3s or K8s is running locally"
        fi
        
        echo "Testing connection..."
        kubectl cluster-info
        ;;
    
    *)
        echo -e "${RED}✗${NC} Invalid option"
        exit 1
        ;;
esac

echo
echo -e "${BLUE}After configuring kubectl, you can:${NC}"
echo "1. Test the connection: kubectl cluster-info"
echo "2. Check if Fleet is installed: kubectl get crd gitrepos.fleet.cattle.io"
echo "3. Run the Fleet deployment: ./deploy.sh"
echo
