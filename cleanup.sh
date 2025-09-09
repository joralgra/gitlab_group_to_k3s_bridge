#!/bin/bash

# Cleanup script for GitLab C2Net deployments
# This script removes all deployments, pods, and secrets created by the deploy.sh script

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to check if kubectl is available
check_kubectl() {
    if ! command -v kubectl &> /dev/null; then
        echo -e "${RED}✗${NC} kubectl is not installed or not in PATH"
        exit 1
    fi
    
    if ! kubectl cluster-info &> /dev/null; then
        echo -e "${RED}✗${NC} kubectl is not configured or K3s cluster is not accessible"
        exit 1
    fi
    
    echo -e "${GREEN}✓${NC} kubectl is configured and K3s cluster is accessible"
}

# Function to show current deployments before deletion
show_current_deployments() {
    echo -e "${YELLOW}→${NC} Current deployments in default namespace:"
    kubectl get deployments -n default 2>/dev/null || echo "No deployments found"
    echo
    
    echo -e "${YELLOW}→${NC} Current pods in default namespace:"
    kubectl get pods -n default 2>/dev/null || echo "No pods found"
    echo
    
    echo -e "${YELLOW}→${NC} Current GitLab secrets:"
    kubectl get secrets -n default | grep gitlab 2>/dev/null || echo "No GitLab secrets found"
    echo
}

# Function to cleanup using YAML files
cleanup_with_yaml() {
    echo -e "${YELLOW}→${NC} Cleaning up using YAML files..."
    
    if [ -d "k8s-jobs" ]; then
        for yaml_file in k8s-jobs/*.yaml; do
            if [ -f "$yaml_file" ]; then
                echo "Deleting resources from $yaml_file..."
                kubectl delete -f "$yaml_file" --ignore-not-found=true
            fi
        done
        echo -e "${GREEN}✓${NC} YAML-based cleanup completed"
    else
        echo -e "${YELLOW}⚠${NC} k8s-jobs directory not found, skipping YAML cleanup"
    fi
}

# Function to cleanup all deployments
cleanup_all_deployments() {
    echo -e "${YELLOW}→${NC} Cleaning up all deployments in default namespace..."
    
    # Delete all deployments
    kubectl delete deployments --all -n default --ignore-not-found=true
    echo -e "${GREEN}✓${NC} All deployments deleted"
    
    # Wait a moment for pods to be terminated
    echo -e "${YELLOW}→${NC} Waiting for pods to terminate..."
    sleep 5
    
    # Force delete any remaining pods if needed
    kubectl delete pods --all -n default --ignore-not-found=true --force --grace-period=0 2>/dev/null || true
    echo -e "${GREEN}✓${NC} All pods cleaned up"
}

# Function to cleanup GitLab secrets
cleanup_gitlab_secrets() {
    echo -e "${YELLOW}→${NC} Cleaning up GitLab registry secrets..."
    
    kubectl delete secrets -l type=docker-registry -n default --ignore-not-found=true
    kubectl delete secret gitlab-registry-secret -n default --ignore-not-found=true 2>/dev/null || true
    
    echo -e "${GREEN}✓${NC} GitLab secrets cleaned up"
}

# Function to verify cleanup
verify_cleanup() {
    echo -e "${YELLOW}→${NC} Verifying cleanup..."
    
    local deployments=$(kubectl get deployments -n default -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    local pods=$(kubectl get pods -n default -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    local gitlab_secrets=$(kubectl get secrets -n default | grep gitlab | wc -l)
    
    if [ -z "$deployments" ] && [ -z "$pods" ] && [ "$gitlab_secrets" -eq 0 ]; then
        echo -e "${GREEN}✓${NC} Cleanup completed successfully!"
        echo "All deployments, pods, and GitLab secrets have been removed."
    else
        echo -e "${YELLOW}⚠${NC} Some resources may still exist:"
        [ -n "$deployments" ] && echo "  Remaining deployments: $deployments"
        [ -n "$pods" ] && echo "  Remaining pods: $pods"
        [ "$gitlab_secrets" -gt 0 ] && echo "  Remaining GitLab secrets: $gitlab_secrets"
    fi
}

# Main cleanup function
main() {
    echo "=== K3s Deployment Cleanup Script ==="
    echo "This script will remove all GitLab C2Net deployments from K3s"
    echo
    
    # Pre-flight checks
    check_kubectl
    
    # Show what will be deleted
    show_current_deployments
    
    # Ask for confirmation unless --force flag is used
    if [ "$1" != "--force" ]; then
        echo -e "${YELLOW}⚠${NC} This will delete all deployments, pods, and GitLab secrets in the default namespace."
        read -p "Do you want to continue? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo "Cleanup cancelled."
            exit 0
        fi
    fi
    
    # Perform cleanup
    cleanup_with_yaml
    cleanup_all_deployments
    cleanup_gitlab_secrets
    
    # Verify cleanup
    verify_cleanup
    
    echo
    echo -e "${GREEN}✓${NC} Cleanup process completed!"
}

# Function to show help
show_help() {
    echo "Usage: $0 [OPTIONS]"
    echo
    echo "Options:"
    echo "  --force     Skip confirmation prompt"
    echo "  --help      Show this help message"
    echo
    echo "Examples:"
    echo "  $0                # Interactive cleanup with confirmation"
    echo "  $0 --force        # Force cleanup without confirmation"
}

# Handle command line arguments
case "$1" in
    --help)
        show_help
        ;;
    --force)
        main --force
        ;;
    "")
        main
        ;;
    *)
        echo "Unknown option: $1"
        show_help
        exit 1
        ;;
esac
