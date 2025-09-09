#!/bin/bash

# Direct K3s deployment script for GitLab C2Net deployments
# This script deploys K3s manifests directly using kubectl

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Source environment variables
if [ -f .env ]; then
    source .env
    echo -e "${GREEN}✓${NC} Loaded environment variables from .env"
else
    echo -e "${RED}✗${NC} Error: .env file not found"
    exit 1
fi

# Function to check if kubectl is available and configured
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

# Function to get deployment resource usage
get_deployment_resources() {
    local deployment_name=$1
    echo -e "${YELLOW}→${NC} Getting resource usage for deployment: $deployment_name"
    
    # Get deployment resource requests and limits
    echo "Resource Requests/Limits:"
    kubectl get deployment "$deployment_name" -n default -o jsonpath='{.spec.template.spec.containers[*].resources}' 2>/dev/null | jq '.' 2>/dev/null || echo "No resource specifications found"
    
    # Get actual resource usage from pods
    echo -e "\nActual Resource Usage (if metrics-server is available):"
    kubectl top pods -n default -l app="$deployment_name" 2>/dev/null || echo "Metrics not available (metrics-server may not be installed)"
    
    echo
}

# Function to wait for deployment readiness and measure time
wait_for_deployment() {
    local deployment_name=$1
    local start_time=$2
    echo -e "${YELLOW}→${NC} Waiting for deployment '$deployment_name' to be ready..."
    
    # Show initial deployment status
    echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Initial deployment status:"
    kubectl get deployment "$deployment_name" -n default 2>/dev/null || echo "Deployment not found yet"
    
    # Wait for deployment to be available (max 5 minutes)
    local timeout_duration=300
    local check_interval=10
    local elapsed=0
    
    while [ $elapsed -lt $timeout_duration ]; do
        if kubectl get deployment "$deployment_name" -n default -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null | grep -q "True"; then
            local end_time=$(date +%s)
            local duration=$((end_time - start_time))
            echo -e "${GREEN}✓${NC} Deployment '$deployment_name' is ready! (took ${duration}s)"
            
            # Show final deployment and pod status
            echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Final status:"
            kubectl get deployment "$deployment_name" -n default -o wide 2>/dev/null
            kubectl get pods -n default -l app="$deployment_name" 2>/dev/null
            
            # Show resource usage for this deployment
            get_deployment_resources "$deployment_name"
            return 0
        fi
        
        # Show progress every 30 seconds
        if [ $((elapsed % 30)) -eq 0 ] && [ $elapsed -gt 0 ]; then
            local current_time=$(date +%s)
            local current_duration=$((current_time - start_time))
            echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Still waiting... (${current_duration}s elapsed)"
            kubectl get deployment "$deployment_name" -n default 2>/dev/null | grep "$deployment_name" || echo "Deployment status unknown"
        fi
        
        sleep $check_interval
        elapsed=$((elapsed + check_interval))
    done
    
    # Timeout reached
    local end_time=$(date +%s)
    local duration=$((end_time - start_time))
    echo -e "${RED}✗${NC} Deployment '$deployment_name' failed to become ready within 5 minutes (${duration}s elapsed)"
    
    # Show final status for troubleshooting
    echo -e "${RED}[$(date +%H:%M:%S)]${NC} Troubleshooting information:"
    kubectl get deployment "$deployment_name" -n default -o wide 2>/dev/null || echo "Deployment not found"
    kubectl get pods -n default -l app="$deployment_name" 2>/dev/null || echo "No pods found"
    kubectl describe deployment "$deployment_name" -n default 2>/dev/null | tail -10 || echo "Could not describe deployment"
    
    return 1
}

# Function to extract deployment name from YAML file
get_deployment_name_from_yaml() {
    local yaml_file=$1
    grep -E "^  name:" "$yaml_file" | head -1 | awk '{print $2}' | tr -d '"' || echo "unknown"
}

# Function to generate detailed timing report
generate_timing_report() {
    local deployment_names=("$@")
    local report_file="deployment_timing_report_$(date +%Y%m%d_%H%M%S).txt"
    
    echo "=== K3S DEPLOYMENT TIMING REPORT ===" > "$report_file"
    echo "Generated: $(date)" >> "$report_file"
    echo "Script: deploy.sh" >> "$report_file"
    echo "Cluster: K3s" >> "$report_file"
    echo >> "$report_file"
    
    echo "DEPLOYMENT DETAILS:" >> "$report_file"
    printf "%-30s %-12s %-20s %-20s\n" "Name" "Duration(s)" "Start Time" "End Time" >> "$report_file"
    printf "%-30s %-12s %-20s %-20s\n" "----" "-----------" "----------" "--------" >> "$report_file"
    
    # This will be populated during actual deployment
    # For now, we just create the structure
    
    echo >> "$report_file"
    echo "RESOURCE USAGE:" >> "$report_file"
    kubectl get nodes -o wide >> "$report_file" 2>/dev/null || echo "Node information not available" >> "$report_file"
    echo >> "$report_file"
    kubectl top nodes >> "$report_file" 2>/dev/null || echo "Node metrics not available" >> "$report_file"
    
    echo -e "${GREEN}✓${NC} Detailed timing report saved to: $report_file"
}

# Function to create GitLab registry secret
create_gitlab_secret() {
    echo -e "${YELLOW}→${NC} Creating GitLab registry secret..."
    
    if [ -z "$GITLAB_TOKEN" ]; then
        echo -e "${RED}✗${NC} GITLAB_TOKEN not set in .env file"
        exit 1
    fi
    
    # Generate the secret using our script
    ./create-gitlab-secret.sh
    
    # Apply the secret
    kubectl apply -f k8s-jobs/gitlab-registry-secret.yaml
    echo -e "${GREEN}✓${NC} GitLab registry secret created"
}

# Function to deploy K3s manifests directly
deploy_manifests() {
    echo -e "${YELLOW}→${NC} Deploying K3s manifests directly..."
    
    local total_start_time=$(date +%s)
    local deployments_count=0
    local successful_deployments=0
    
    # Arrays to store deployment timing information
    declare -a deployment_names=()
    declare -a deployment_times=()
    declare -a deployment_statuses=()
    
    # Apply all YAML files in k8s-jobs directory
    if [ -d "k8s-jobs" ]; then
        echo -e "\n${YELLOW}=== DEPLOYMENT TIMING REPORT ===${NC}"
        echo "Starting deployment process at: $(date)"
        echo
        
        for yaml_file in k8s-jobs/*.yaml; do
            if [ -f "$yaml_file" ] && [[ "$yaml_file" != *"secret.yaml" ]]; then
                local deployment_start_time=$(date +%s)
                local deployment_start_date=$(date)
                echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Applying $yaml_file..."
                
                # Apply the manifest
                if kubectl apply -f "$yaml_file"; then
                    # Extract deployment name and wait for readiness
                    local deployment_name=$(get_deployment_name_from_yaml "$yaml_file")
                    deployments_count=$((deployments_count + 1))
                    
                    echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Deployment name: $deployment_name"
                    echo -e "${YELLOW}[$(date +%H:%M:%S)]${NC} Started at: $deployment_start_date"
                    
                    if wait_for_deployment "$deployment_name" "$deployment_start_time"; then
                        successful_deployments=$((successful_deployments + 1))
                        local end_time=$(date +%s)
                        local duration=$((end_time - deployment_start_time))
                        
                        # Store deployment information
                        deployment_names+=("$deployment_name")
                        deployment_times+=("$duration")
                        deployment_statuses+=("SUCCESS")
                        
                        echo -e "${GREEN}[$(date +%H:%M:%S)]${NC} ✓ $deployment_name deployed successfully in ${duration}s"
                    else
                        local end_time=$(date +%s)
                        local duration=$((end_time - deployment_start_time))
                        
                        # Store deployment information
                        deployment_names+=("$deployment_name")
                        deployment_times+=("$duration")
                        deployment_statuses+=("FAILED")
                        
                        echo -e "${RED}[$(date +%H:%M:%S)]${NC} ✗ $deployment_name failed after ${duration}s"
                    fi
                else
                    echo -e "${RED}✗${NC} Failed to apply $yaml_file"
                fi
                echo "----------------------------------------"
            fi
        done
        
        local total_end_time=$(date +%s)
        local total_duration=$((total_end_time - total_start_time))
        
        # Print detailed timing summary
        echo -e "\n${GREEN}=== DEPLOYMENT TIMING SUMMARY ===${NC}"
        echo "Completed at: $(date)"
        echo
        printf "%-30s %-10s %-12s\n" "DEPLOYMENT NAME" "STATUS" "TIME (seconds)"
        printf "%-30s %-10s %-12s\n" "------------------------------" "----------" "------------"
        
        local total_deployment_time=0
        for i in "${!deployment_names[@]}"; do
            local name="${deployment_names[$i]}"
            local time="${deployment_times[$i]}"
            local status="${deployment_statuses[$i]}"
            
            if [ "$status" = "SUCCESS" ]; then
                printf "%-30s ${GREEN}%-10s${NC} %-12s\n" "$name" "$status" "${time}s"
            else
                printf "%-30s ${RED}%-10s${NC} %-12s\n" "$name" "$status" "${time}s"
            fi
            
            total_deployment_time=$((total_deployment_time + time))
        done
        
        echo
        echo -e "${GREEN}→${NC} Overall Summary:"
        echo "  Total deployments processed: $deployments_count"
        echo "  Successful deployments: $successful_deployments"
        echo "  Failed deployments: $((deployments_count - successful_deployments))"
        echo "  Total deployment time: ${total_deployment_time}s"
        echo "  Total script execution time: ${total_duration}s"
        echo "  Average deployment time: $((deployments_count > 0 ? total_deployment_time / deployments_count : 0))s"
        
        if [ $successful_deployments -lt $deployments_count ]; then
            echo -e "${YELLOW}⚠${NC} Some deployments may not be fully ready"
        fi
    else
        echo -e "${RED}✗${NC} k8s-jobs directory not found"
        exit 1
    fi
}

# Function to check deployment status
check_deployment_status() {
    echo -e "${YELLOW}→${NC} Checking deployment status..."
    
    # Check deployment status
    echo "Deployments status:"
    kubectl get deployments -n default || echo "No deployments found"
    
    echo -e "\nPods status:"
    kubectl get pods -n default || echo "No pods found"
    
    echo -e "\nSecrets status:"
    kubectl get secrets -n default | grep gitlab || echo "No GitLab secrets found"
    
    # Show resource usage for all deployments
    echo -e "\n${YELLOW}→${NC} Resource usage summary:"
    local deployments=$(kubectl get deployments -n default -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    
    if [ -n "$deployments" ]; then
        for deployment in $deployments; do
            echo -e "\n--- Deployment: $deployment ---"
            get_deployment_resources "$deployment"
        done
    else
        echo "No deployments found to check resources"
    fi
}

# Function to show only deployment timing information
show_deployment_timings() {
    echo -e "${YELLOW}=== DEPLOYMENT TIMING ANALYSIS ===${NC}"
    echo "Analyzing current deployments..."
    echo
    
    # Get all deployments
    local deployments=$(kubectl get deployments -n default -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    
    if [ -n "$deployments" ]; then
        printf "%-30s %-15s %-20s\n" "DEPLOYMENT NAME" "AGE" "READY STATUS"
        printf "%-30s %-15s %-20s\n" "------------------------------" "---------------" "--------------------"
        
        for deployment in $deployments; do
            local age=$(kubectl get deployment "$deployment" -n default -o jsonpath='{.metadata.creationTimestamp}' 2>/dev/null)
            local ready=$(kubectl get deployment "$deployment" -n default -o jsonpath='{.status.readyReplicas}/{.spec.replicas}' 2>/dev/null)
            local status=$(kubectl get deployment "$deployment" -n default -o jsonpath='{.status.conditions[?(@.type=="Available")].status}' 2>/dev/null)
            
            if [ "$status" = "True" ]; then
                printf "%-30s %-15s ${GREEN}%-20s${NC}\n" "$deployment" "$(kubectl get deployment "$deployment" -n default --no-headers | awk '{print $5}')" "$ready (Ready)"
            else
                printf "%-30s %-15s ${RED}%-20s${NC}\n" "$deployment" "$(kubectl get deployment "$deployment" -n default --no-headers | awk '{print $5}')" "$ready (Not Ready)"
            fi
        done
        
        echo
        echo -e "${YELLOW}→${NC} Detailed deployment information:"
        kubectl get deployments -n default -o wide
        
        echo
        echo -e "${YELLOW}→${NC} Pod status for all deployments:"
        kubectl get pods -n default -o wide
        
    else
        echo "No deployments found in the default namespace"
    fi
    
    echo
    echo -e "${YELLOW}→${NC} To run a new deployment with timing, use:"
    echo "  $0                    # Run full deployment with timing"
    echo "  $0 --monitor         # Monitor existing deployments"
    echo "  $0 --status          # Check current status"
}

# Function to monitor deployment
monitor_deployment() {
    echo -e "${YELLOW}→${NC} Monitoring deployment (Press Ctrl+C to stop)..."
    
    while true; do
        clear
        echo "=== Deployment Monitor ==="
        echo "Time: $(date)"
        echo
        
        # Monitor deployment
        echo "Deployments Status:"
        kubectl get deployments -n default -o custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,UP-TO-DATE:.status.updatedReplicas,AVAILABLE:.status.availableReplicas || echo "No deployments found"
        echo
        
        echo "Pods Status:"
        kubectl get pods -n default -o wide | head -10 || echo "No pods found"
        echo
        
        echo "Resource Usage (CPU/Memory):"
        kubectl top pods -n default 2>/dev/null || echo "Resource metrics not available (metrics-server may not be installed)"
        echo
        
        echo "Node Resource Usage:"
        kubectl top nodes 2>/dev/null || echo "Node metrics not available"
        echo
        
        echo "Secrets Status:"
        kubectl get secrets -n default | grep gitlab || echo "No GitLab secrets found"
        
        sleep 5
    done
}

# Main execution
main() {
    local script_start_time=$(date +%s)
    
    echo "=== Direct K3s Deployment Script ==="
    echo "Deploying GitLab C2Net deployments using kubectl on K3s"
    echo "Start time: $(date)"
    echo
    
    # Pre-flight checks
    check_kubectl
    
    # Create GitLab secret
    create_gitlab_secret
    
    # Deploy manifests
    deploy_manifests
    
    # Check status
    check_deployment_status
    
    local script_end_time=$(date +%s)
    local total_script_duration=$((script_end_time - script_start_time))
    
    echo
    echo -e "${GREEN}✓${NC} Deployment completed successfully!"
    echo -e "${GREEN}→${NC} Total script execution time: ${total_script_duration}s"
    echo "End time: $(date)"
    echo
    echo "To monitor the deployment, run:"
    echo "  kubectl get deployments -n default -w"
    echo "  kubectl get pods -n default -w"
    echo "  kubectl get secrets -n default | grep gitlab"
    echo "  kubectl top pods -n default (for resource usage)"
    echo
    echo "Or run this script with --monitor flag:"
    echo "  $0 --monitor"
}

# Handle command line arguments
if [ "$1" = "--monitor" ]; then
    monitor_deployment
elif [ "$1" = "--status" ]; then
    check_deployment_status
elif [ "$1" = "--timing" ] || [ "$1" = "--times" ]; then
    show_deployment_timings
elif [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
    echo "Usage: $0 [option]"
    echo
    echo "Options:"
    echo "  (no args)    Run full deployment with detailed timing"
    echo "  --monitor    Monitor existing deployments in real-time"
    echo "  --status     Check current deployment status"
    echo "  --timing     Show deployment timing analysis"
    echo "  --times      Alias for --timing"
    echo "  --help       Show this help message"
    echo
    echo "Examples:"
    echo "  $0                 # Deploy with timing measurements"
    echo "  $0 --timing        # Analyze current deployment times"
    echo "  $0 --monitor       # Monitor deployments in real-time"
else
    main
fi
