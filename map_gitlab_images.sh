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

# --- Fetch projects in group ---
echo "Fetching projects for group $GROUP_ID..."

projects=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" "$GITLAB_API/groups/$GROUP_ID/projects?per_page=100" | jq -r '.[].path_with_namespace')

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

  # Generate Kubernetes Job YAML
  job_name=$(echo "$project" | tr '/_' '-' | tr '[:upper:]' '[:lower:]')

  cat > "$OUTPUT_DIR/job-$job_name.yaml" <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: $job_name
spec:
  template:
    spec:
      containers:
      - name: $job_name
        image: $image
        imagePullPolicy: Always
      restartPolicy: Never
      imagePullSecrets:
      - name: gitlab-group-secret
EOF

  echo "✅ Mapped $project to $image"
done

echo
echo "📄 Mapping saved to: gitlab-images.csv"
echo "📁 YAML Jobs saved to: $OUTPUT_DIR/"
