#!/bin/bash
set -e

# Load environment variables
if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
else
  echo "❌ .env file not found."
  exit 1
fi

# --- Ensure output directory exists ---
mkdir -p "$OUTPUT_DIR"

# --- URL encode function ---
urlencode() {
  jq -nr --arg x "$1" '$x|@uri'
}

# --- Test GitLab API connection ---
echo "Testing GitLab API connection..."
test_response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/user")
if echo "$test_response" | jq -e '.message == "401 Unauthorized"' >/dev/null 2>&1; then
  echo "❌ GitLab token is invalid or expired."
  echo ""
  echo "To fix this:"
  echo "1. Go to: https://gitlab-cigip.alc.upv.es/-/profile/personal_access_tokens"
  echo "2. Create a new Personal Access Token with scopes: 'read_api' and 'read_registry'"
  echo "3. Update the GITLAB_TOKEN in your .env file with the new token"
  echo ""
  echo "API Response:"
  echo "$test_response" | jq .
  exit 1
elif ! echo "$test_response" | jq empty 2>/dev/null; then
  echo "❌ Invalid response from GitLab API. Response: $test_response"
  exit 1
else
  username=$(echo "$test_response" | jq -r '.username // "unknown"')
  echo "✅ Successfully authenticated as: $username"
fi

# --- Fetch projects in group ---
echo "Fetching projects for group $GROUP_ID..."

# Try with GROUP_ID as is first
encoded_group=$(urlencode "$GROUP_ID")
response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/groups/$encoded_group/projects?per_page=100")

# Check if response indicates group not found, then try to find group by path
if echo "$response" | jq -e '.message == "404 Group Not Found"' >/dev/null 2>&1; then
  echo "⚠️  Group not found with ID '$GROUP_ID', searching by path..."
  
  # Search for groups by path
  groups_response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/groups?search=$GROUP_ID")
  
  if echo "$groups_response" | jq -e 'length > 0' >/dev/null 2>&1; then
    actual_group_id=$(echo "$groups_response" | jq -r '.[0].id')
    echo "✅ Found group with ID: $actual_group_id"
    response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/groups/$actual_group_id/projects?per_page=100")
  else
    echo "❌ No group found with path '$GROUP_ID'"
    exit 1
  fi
fi

# Check if response is still an error
if echo "$response" | jq -e 'has("message")' >/dev/null 2>&1; then
  echo "❌ API Error:"
  echo "$response" | jq .
  exit 1
fi

# Check if response is valid JSON and is an array
if echo "$response" | jq empty 2>/dev/null; then
  if echo "$response" | jq -e 'type == "array"' >/dev/null; then
    projects=$(echo "$response" | jq -r '.[].path_with_namespace')
    project_count=$(echo "$response" | jq length)
    echo "✅ Found $project_count projects"
  else
    echo "❌ API response is not an array. Response:"
    echo "$response" | jq .
    exit 1
  fi
else
  echo "❌ Invalid JSON response from GitLab API"
  echo "Response: $response"
  exit 1
fi

if [ -z "$projects" ]; then
  echo "❌ No projects found in group $GROUP_ID"
  exit 1
fi

echo "project,image" > gitlab-images.csv

for project in $projects; do
  encoded_project=$(urlencode "$project")

  # Get registry repo ID
  repo_json=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/projects/$encoded_project/registry/repositories")
  repo_id=$(echo "$repo_json" | jq -r '.[0].id // empty')

  if [ -z "$repo_id" ]; then
    echo "⚠️  No registry for $project, skipping..."
    continue
  fi

  # Get latest tag
  latest_tag=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/projects/$encoded_project/registry/repositories/$repo_id/tags" | jq -r '.[0].name // empty')

  if [ -z "$latest_tag" ]; then
    echo "⚠️  No tags for $project, skipping..."
    continue
  fi

  image="registry.gitlab.com/$project:$latest_tag"
  echo "$project,$image" >> gitlab-images.csv

  # Generate Kubernetes Deployment YAML
  deployment_name=$(echo "$project" | tr '/_' '-' | tr '[:upper:]' '[:lower:]')

  cat > "$OUTPUT_DIR/deployment-$deployment_name.yaml" <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $deployment_name
  labels:
    app: $deployment_name
spec:
  replicas: 1
  selector:
    matchLabels:
      app: $deployment_name
  template:
    metadata:
      labels:
        app: $deployment_name
    spec:
      containers:
      - name: $deployment_name
        image: $image
        imagePullPolicy: Always
        ports:
        - containerPort: 8080
      imagePullSecrets:
      - name: gitlab-group-secret
EOF

  echo "✅ Mapped $project to $image"
done

echo
echo "📄 Mapping saved to: gitlab-images.csv"
echo "📁 YAML Deployments saved to: $OUTPUT_DIR/"
