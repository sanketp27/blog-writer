#!/bin/bash
set -e

# =============================================================================
#  Blog Writer Agent — Cloud Run Deployment Script
# =============================================================================
#  This script deploys the blogger_agent to Google Cloud Run using the ADK CLI.
#
#  Prerequisites:
#    - Google Cloud SDK (gcloud) installed and authenticated
#    - A Google Cloud project with billing enabled
#    - setup.sh has been run successfully
#
#  Usage:
#    chmod +x deploy.sh
#    ./deploy.sh
#
#  What this script does:
#    1. Validates prerequisites (gcloud, authentication, project)
#    2. Sets up environment variables for deployment
#    3. Enables required GCP APIs (Cloud Run, Artifact Registry, Cloud Build)
#    4. Creates a dedicated service account with least-privilege IAM roles
#    5. Prepares the deployment .env file
#    6. Deploys the agent to Cloud Run via `adk deploy cloud_run`
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()    { echo -e "${CYAN}[INFO]${NC}  $1"; }
success() { echo -e "${GREEN}[  OK]${NC}  $1"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $1"; }
error()   { echo -e "${RED}[FAIL]${NC}  $1"; }
step()    { echo -e "\n${BOLD}============================================${NC}"; echo -e "${BOLD}  $1${NC}"; echo -e "${BOLD}============================================${NC}"; }

# ─────────────────────────────────────────────────────────────────────────────
# Configuration — Edit these if needed
# ─────────────────────────────────────────────────────────────────────────────
SERVICE_NAME="blog-writer-agent"
REGION="asia-south1"                         # Change to your preferred region
SA_NAME="blogger-agent-sa"                   # Service account name
ADK_VERSION="1.28.0"                         # ADK version to deploy with

# ─────────────────────────────────────────────────────────────────────────────
# Step 1: Validate Prerequisites
# ─────────────────────────────────────────────────────────────────────────────
step "Step 1/6 — Validating Prerequisites"

# Check gcloud
if ! command -v gcloud &> /dev/null; then
    error "gcloud CLI is not installed."
    echo "  Install from: https://cloud.google.com/sdk/docs/install"
    exit 1
fi
success "gcloud CLI found."

# Check authentication
ACCOUNT=$(gcloud config get-value account 2>/dev/null)
if [ -z "$ACCOUNT" ] || [ "$ACCOUNT" == "(unset)" ]; then
    error "Not authenticated with gcloud."
    echo "  Run: gcloud auth login"
    exit 1
fi
success "Authenticated as: $ACCOUNT"

# Check project
PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
if [ -z "$PROJECT_ID" ] || [ "$PROJECT_ID" == "(unset)" ]; then
    error "No Google Cloud project set."
    echo "  Run: gcloud config set project <YOUR_PROJECT_ID>"
    exit 1
fi
success "Project: $PROJECT_ID"

# Derived variables
SERVICE_ACCOUNT="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo ""
info "Deployment Configuration:"
echo "  ┌─────────────────────────────────────────────────"
echo "  │  Service Name:     $SERVICE_NAME"
echo "  │  Region:           $REGION"
echo "  │  Project:          $PROJECT_ID"
echo "  │  Service Account:  $SERVICE_ACCOUNT"
echo "  │  ADK Version:      $ADK_VERSION"
echo "  └─────────────────────────────────────────────────"
echo ""
read -p "  Continue with this configuration? (Y/n): " CONFIRM
CONFIRM=${CONFIRM:-Y}
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    info "Deployment cancelled."
    exit 0
fi

# ─────────────────────────────────────────────────────────────────────────────
# Step 2: Enable Required APIs
# ─────────────────────────────────────────────────────────────────────────────
step "Step 2/6 — Enabling Required GCP APIs"

DEPLOY_APIS=(
    "aiplatform.googleapis.com"           # Vertex AI
    "generativelanguage.googleapis.com"   # Gemini / Generative AI
    "run.googleapis.com"                  # Cloud Run
    "cloudbuild.googleapis.com"           # Cloud Build (for container builds)
    "artifactregistry.googleapis.com"     # Artifact Registry (container images)
    "customsearch.googleapis.com"         # Google Custom Search
)

for api in "${DEPLOY_APIS[@]}"; do
    info "Enabling $api ..."
    gcloud services enable "$api" --project="$PROJECT_ID" --quiet
done
success "All required APIs enabled."

# ─────────────────────────────────────────────────────────────────────────────
# Step 3: Create Service Account
# ─────────────────────────────────────────────────────────────────────────────
step "Step 3/6 — Setting Up Service Account"

# Check if service account already exists
SA_EXISTS=$(gcloud iam service-accounts list \
    --filter="email=$SERVICE_ACCOUNT" \
    --format="value(email)" \
    --project="$PROJECT_ID" 2>/dev/null)

if [ -z "$SA_EXISTS" ]; then
    info "Creating service account: $SA_NAME ..."
    gcloud iam service-accounts create "$SA_NAME" \
        --display-name="Blog Writer Agent Service Account" \
        --project="$PROJECT_ID"
    success "Service account created."
else
    success "Service account already exists: $SERVICE_ACCOUNT"
fi

# ─────────────────────────────────────────────────────────────────────────────
# Step 4: Grant IAM Roles
# ─────────────────────────────────────────────────────────────────────────────
step "Step 4/6 — Granting IAM Permissions"

IAM_ROLES=(
    "roles/aiplatform.user"           # Vertex AI — call Gemini models
    "roles/logging.logWriter"         # Cloud Logging — write logs
    "roles/cloudtrace.agent"          # Cloud Trace — write traces
)

for role in "${IAM_ROLES[@]}"; do
    info "Granting $role ..."
    gcloud projects add-iam-policy-binding "$PROJECT_ID" \
        --member="serviceAccount:$SERVICE_ACCOUNT" \
        --role="$role" \
        --quiet > /dev/null 2>&1
done
success "All IAM roles granted."

# ─────────────────────────────────────────────────────────────────────────────
# Step 5: Prepare .env for Deployment
# ─────────────────────────────────────────────────────────────────────────────
step "Step 5/6 — Preparing Environment"

ENV_FILE="$SCRIPT_DIR/.env"

cat <<EOF > "$ENV_FILE"
# ─── Blog Writer Agent — Deployment Environment Variables ────────────
# Generated by deploy.sh on $(date '+%Y-%m-%d %H:%M:%S')

GOOGLE_CLOUD_PROJECT=$PROJECT_ID
GOOGLE_CLOUD_LOCATION=global
GOOGLE_GENAI_USE_VERTEXAI=True

# Deployment config
PROJECT_ID=$PROJECT_ID
REGION=$REGION
SERVICE_NAME=$SERVICE_NAME
SA_NAME=$SA_NAME
SERVICE_ACCOUNT=$SERVICE_ACCOUNT
EOF

success "Environment file written to $ENV_FILE"

# Source it for this session
source "$ENV_FILE"

# ─────────────────────────────────────────────────────────────────────────────
# Step 6: Deploy to Cloud Run
# ─────────────────────────────────────────────────────────────────────────────
step "Step 6/6 — Deploying to Cloud Run"

echo ""
info "This will:"
echo "  1. Package the blogger_agent code"
echo "  2. Build a container image via Cloud Build"
echo "  3. Push the image to Artifact Registry"
echo "  4. Deploy the container to Cloud Run"
echo ""
warn "This may take 3–5 minutes on first deploy."
echo ""

cd "$SCRIPT_DIR"

uvx --from "google-adk==${ADK_VERSION}" \
  adk deploy cloud_run \
    --project="$PROJECT_ID" \
    --region="$REGION" \
    --service_name="$SERVICE_NAME" \
    --with_ui \
    . \
    -- \
    --labels="app=blog-writer-agent" \
    --service-account="$SERVICE_ACCOUNT"

# ─────────────────────────────────────────────────────────────────────────────
# Done!
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}============================================${NC}"
echo -e "${GREEN}  ✅ Deployment Complete!${NC}"
echo -e "${GREEN}============================================${NC}"
echo ""
echo "  Your Blog Writer Agent is now live on Cloud Run."
echo ""
echo "  To get the service URL:"
echo "    gcloud run services describe $SERVICE_NAME --region=$REGION --format='value(status.url)'"
echo ""
echo "  To view logs:"
echo "    gcloud run services logs read $SERVICE_NAME --region=$REGION --limit=50"
echo ""
echo "  To delete the deployment:"
echo "    gcloud run services delete $SERVICE_NAME --region=$REGION"
echo ""
