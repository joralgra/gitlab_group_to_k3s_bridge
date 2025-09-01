# GitLab Registry to K3s Image Mapper

A DevOps automation tool that discovers container images from GitLab registries and generates Kubernetes Job manifests for deployment in K3s clusters.

## Overview

This project automates the process of:
- Discovering projects and container images in a GitLab group
- Fetching the latest image tags from GitLab container registries
- Generating Kubernetes Job YAML manifests for batch processing
- Creating a mapping CSV file for tracking image deployments

## Project Structure

```
├── README.md
├── gitlab-images.csv          # Generated mapping file
├── map_gitlab_images.sh       # Main automation script
├── k8s-jobs/                  # Generated Kubernetes Job manifests
│   ├── job-c2net-sdk.yaml
│   ├── job-c2net-test-alg-8c193.yaml
│   └── job-c2net-test-alg-d378a.yaml
└── .env                       # Environment configuration (create this)
```

## Prerequisites

- **GitLab API Access**: Personal access token with `read_registry` permissions
- **Dependencies**: 
  - `curl` - for API requests
  - `jq` - for JSON parsing
  - `bash` - for script execution
- **Kubernetes Cluster**: K3s or any Kubernetes cluster
- **Image Pull Secret**: GitLab registry authentication configured in your cluster

## Setup

### 1. Create Environment Configuration

Create a `.env` file in the project root:

```bash
# GitLab Configuration
GITLAB_TOKEN=your_gitlab_personal_access_token
GITLAB_API=https://gitlab.com/api/v4
GROUP_ID=your_gitlab_group_id

# Output Configuration
OUTPUT_DIR=k8s-jobs
```

### 2. Configure GitLab Registry Authentication

Create a Kubernetes secret for GitLab registry access:

```bash
kubectl create secret docker-registry gitlab-group-secret \
  --docker-server=registry.gitlab.com \
  --docker-username=your_username \
  --docker-password=your_access_token \
  --docker-email=your_email
```

## Usage

### Run the Mapping Script

Execute the main script to discover images and generate Kubernetes manifests:

```bash
chmod +x map_gitlab_images.sh
./map_gitlab_images.sh
```

### Script Output

The script will:
1. Fetch all projects in the specified GitLab group
2. Check each project for container registries
3. Get the latest image tag for each registry
4. Generate `gitlab-images.csv` with project-to-image mappings
5. Create Kubernetes Job YAML files in the `k8s-jobs/` directory

### Deploy Jobs to Kubernetes

Deploy individual jobs:

```bash
kubectl apply -f k8s-jobs/job-c2net-sdk.yaml
```

Deploy all jobs:

```bash
kubectl apply -f k8s-jobs/
```

### Monitor Job Execution

Check job status:

```bash
kubectl get jobs
kubectl describe job c2net-sdk
kubectl logs job/c2net-sdk
```

## Generated Files

### gitlab-images.csv
A CSV mapping file containing:
- `project`: GitLab project path
- `image`: Full container image URL with tag

Example:
```csv
project,image
c2net/sdk,registry.gitlab.com/c2net/sdk:0.08
c2net/TEST_ALG_8C193,registry.gitlab.com/c2net/TEST_ALG_8C193:latest
```

### Kubernetes Job Manifests

Each generated YAML file contains:
- Kubernetes Job specification
- Container configuration with GitLab registry image
- Image pull policy set to `Always`
- Reference to GitLab registry secret
- Standardized naming (GitLab paths converted to valid K8s names)

## Configuration Options

### Environment Variables

| Variable | Description | Required |
|----------|-------------|----------|
| `GITLAB_TOKEN` | GitLab personal access token | Yes |
| `GITLAB_API` | GitLab API base URL | Yes |
| `GROUP_ID` | GitLab group ID to scan | Yes |
| `OUTPUT_DIR` | Directory for generated YAML files | No (default: k8s-jobs) |

### Script Behavior

- **Image Selection**: Always uses the latest available tag
- **Naming Convention**: Converts `/` and `_` to `-`, lowercases names
- **Error Handling**: Skips projects without registries or tags
- **Output**: Creates both CSV mapping and individual YAML files

## Troubleshooting

### Common Issues

1. **No .env file found**
   - Ensure `.env` file exists with required variables

2. **GitLab API authentication failed**
   - Verify `GITLAB_TOKEN` has correct permissions
   - Check if token has `read_registry` scope

3. **No registry found for project**
   - Some projects may not have container registries
   - This is normal and will be skipped with a warning

4. **Kubernetes deployment fails**
   - Verify `gitlab-group-secret` is created in the correct namespace
   - Check if the K8s cluster can reach `registry.gitlab.com`

### Debug Mode

Add debug output to the script:

```bash
set -x  # Add this line at the beginning of map_gitlab_images.sh
```

## Use Cases

This tool is particularly useful for:
- **Batch Processing**: Running multiple containerized algorithms or processes
- **CI/CD Automation**: Automatically deploying latest images to K8s
- **Testing Workflows**: Running test suites across multiple projects
- **Research Projects**: Managing containerized experiments or algorithms

## License

This project is part of a Master's Thesis (TFM) research work.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test with your GitLab setup
5. Submit a pull request

---

*Generated for Master's Thesis project - GitLab Registry to K3s Image Deployment*
