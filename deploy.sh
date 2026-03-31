#!/bin/bash

# =============================================================================
#  📝 Blog Writer Agent — Interactive Cloud Run Deployment
# =============================================================================
#
#  This script walks you through deploying the blogger_agent to Google Cloud
#  Run step by step. Before each step, it shows you exactly what will happen
#  and asks for your confirmation before proceeding.
#
#  Usage:
#    chmod +x deploy.sh
#    ./deploy.sh
#
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Colors & Helpers ─────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

info()    { echo -e "${CYAN}  ℹ ${NC} $1"; }
success() { echo -e "${GREEN}  ✔ ${NC} $1"; }
warn()    { echo -e "${YELLOW}  ⚠ ${NC} $1"; }
fail()    { echo -e "${RED}  ✖ ${NC} $1"; }

header() {
    echo ""
    echo -e "${BOLD}┌──────────────────────────────────────────────────────────┐${NC}"
    echo -e "${BOLD}│  $1${NC}"
    echo -e "${BOLD}└──────────────────────────────────────────────────────────┘${NC}"
}

# Ask user to review and continue. If they type 'n', exit.
ask_continue() {
    echo ""
    echo -e "${DIM}────────────────────────────────────────────────────────────${NC}"
    read -p "  ▸ Ready to proceed? (Y/n): " REPLY
    REPLY=${REPLY:-Y}
    if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
        echo ""
        warn "Deployment paused by user. You can re-run ./deploy.sh to continue."
        exit 0
    fi
    echo ""
}


# =============================================================================
#  STEP 1 — Verify Prerequisites
# =============================================================================
header "Step 1 of 7 — Verify Prerequisites"

echo ""
info "Checking that your environment is ready before we begin..."
echo ""
echo "  This step will verify:"
echo "    • gcloud CLI is installed"
echo "    • You are authenticated with a Google account"
echo "    • A Google Cloud project is set"
echo ""

# --- gcloud ---
if ! command -v gcloud &> /dev/null; then
    fail "gcloud CLI is NOT installed."
    echo ""
    echo "  Install it from: https://cloud.google.com/sdk/docs/install"
    echo "  Then re-run this script."
    exit 1
fi
success "gcloud CLI found: $(gcloud --version 2>/dev/null | head -1)"

# --- Authentication ---
ACCOUNT=$(gcloud config get-value account 2>/dev/null)
if [ -z "$ACCOUNT" ] || [ "$ACCOUNT" == "(unset)" ]; then
    fail "You are not authenticated with gcloud."
    echo ""
    echo "  Run these commands first:"
    echo "    gcloud auth login"
    echo "    gcloud auth application-default login"
    exit 1
fi
success "Authenticated as: ${BOLD}$ACCOUNT${NC}"

# --- Project ---
PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
if [ -z "$PROJECT_ID" ] || [ "$PROJECT_ID" == "(unset)" ]; then
    fail "No Google Cloud project is set."
    echo ""
    echo "  Run: gcloud config set project <YOUR_PROJECT_ID>"
    exit 1
fi
success "Google Cloud Project: ${BOLD}$PROJECT_ID${NC}"

# --- Project Number ---
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format="value(projectNumber)" 2>/dev/null)
if [ -z "$PROJECT_NUMBER" ]; then
    warn "Could not retrieve project number. This is non-critical."
    PROJECT_NUMBER="unknown"
else
    success "Project Number: $PROJECT_NUMBER"
fi

echo ""
success "All prerequisites verified!"

ask_continue


# =============================================================================
#  STEP 2 — Configure Deployment Settings
# =============================================================================
header "Step 2 of 7 — Configure Deployment Settings"

echo ""
info "Setting up deployment variables."
echo ""
echo "  These define your Cloud Run service name, region, service account,"
echo "  and ADK version. Review the defaults below and confirm."
echo ""

# ── Defaults (edit here if needed) ──
SERVICE_NAME="blog-writer-agent"
REGION="asia-south1"
SA_NAME="blogger-agent-sa"
ADK_VERSION="1.28.0"
MODEL="gemini-2.5-flash"

# ── Derived ──
SERVICE_ACCOUNT="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo -e "  ${BOLD}Deployment Configuration:${NC}"
echo ""
echo "  ┌────────────────────────────────────────────────────────────"
echo "  │  PROJECT_ID        $PROJECT_ID"
echo "  │  PROJECT_NUMBER    $PROJECT_NUMBER"
echo "  │  SERVICE_NAME      $SERVICE_NAME"
echo "  │  REGION            $REGION"
echo "  │  SA_NAME           $SA_NAME"
echo "  │  SERVICE_ACCOUNT   $SERVICE_ACCOUNT"
echo "  │  ADK_VERSION       $ADK_VERSION"
echo "  │  MODEL             $MODEL"
echo "  └────────────────────────────────────────────────────────────"

ask_continue


# =============================================================================
#  STEP 3 — Create .env File
# =============================================================================
header "Step 3 of 7 — Create .env File"

ENV_FILE="$SCRIPT_DIR/.env"

echo ""
info "Creating the .env file with your project configuration."
echo ""
echo "  This file will be written to:"
echo "    $ENV_FILE"
echo ""
echo "  It will contain:"
echo "    PROJECT_ID=$PROJECT_ID"
echo "    PROJECT_NUMBER=$PROJECT_NUMBER"
echo "    SA_NAME=$SA_NAME"
echo "    SERVICE_ACCOUNT=$SERVICE_ACCOUNT"
echo "    MODEL=$MODEL"
echo "    GOOGLE_CLOUD_PROJECT=$PROJECT_ID"
echo "    GOOGLE_CLOUD_LOCATION=global"
echo "    GOOGLE_GENAI_USE_VERTEXAI=True"
echo ""

if [ -f "$ENV_FILE" ]; then
    warn ".env file already exists. It will be overwritten."
fi

ask_continue

cat <<EOF > "$ENV_FILE"
# ─── Blog Writer Agent — Environment Variables ──────────────────────
# Generated by deploy.sh on $(date '+%Y-%m-%d %H:%M:%S')

# Google Cloud Configuration
PROJECT_ID=$PROJECT_ID
PROJECT_NUMBER=$PROJECT_NUMBER
GOOGLE_CLOUD_PROJECT=$PROJECT_ID
GOOGLE_CLOUD_LOCATION=global
GOOGLE_GENAI_USE_VERTEXAI=True

# Model
MODEL=$MODEL

# Service Account
SA_NAME=$SA_NAME
SERVICE_ACCOUNT=$SERVICE_ACCOUNT
EOF

success ".env file created."
echo ""

# Load into current session
source "$ENV_FILE"
success "Variables loaded into current shell session."

ask_continue


# =============================================================================
#  STEP 4 — Enable Required GCP APIs
# =============================================================================
header "Step 4 of 7 — Enable Required GCP APIs"

echo ""
info "The following APIs need to be enabled in your project:"
echo ""
echo "  │  aiplatform.googleapis.com           → Vertex AI (Gemini models)"
echo "  │  generativelanguage.googleapis.com   → Generative AI"
echo "  │  run.googleapis.com                  → Cloud Run (hosting)"
echo "  │  cloudbuild.googleapis.com           → Cloud Build (container build)"
echo "  │  artifactregistry.googleapis.com     → Artifact Registry (images)"
echo "  │  customsearch.googleapis.com         → Google Search (agent tool)"
echo ""
warn "This may take a minute per API."

ask_continue

DEPLOY_APIS=(
    "aiplatform.googleapis.com"
    "generativelanguage.googleapis.com"
    "run.googleapis.com"
    "cloudbuild.googleapis.com"
    "artifactregistry.googleapis.com"
    "customsearch.googleapis.com"
)

for api in "${DEPLOY_APIS[@]}"; do
    info "Enabling $api ..."
    gcloud services enable "$api" --project="$PROJECT_ID" --quiet
    success "$api enabled."
done

echo ""
success "All required APIs are enabled!"

ask_continue


# =============================================================================
#  STEP 5 — Create Service Account & Grant IAM Roles
# =============================================================================
header "Step 5 of 7 — Set Up IAM (Service Account & Permissions)"

echo ""
info "This step creates a dedicated service account for your Cloud Run service"
info "and grants it least-privilege access."
echo ""
echo "  Service Account:  $SERVICE_ACCOUNT"
echo ""
echo "  IAM Roles to grant:"
echo "    • roles/aiplatform.user      → Call Gemini models via Vertex AI"
echo "    • roles/logging.logWriter    → Write application logs"
echo "    • roles/cloudtrace.agent     → Write trace data"
echo ""
info "By using a dedicated identity, the agent only gets the exact"
info "permissions it needs — not the broad defaults."

ask_continue

# ── Create Service Account ──
SA_EXISTS=$(gcloud iam service-accounts list \
    --filter="email=$SERVICE_ACCOUNT" \
    --format="value(email)" \
    --project="$PROJECT_ID" 2>/dev/null)

if [ -z "$SA_EXISTS" ]; then
    info "Creating service account: $SA_NAME ..."
    gcloud iam service-accounts create "$SA_NAME" \
        --display-name="Blog Writer Agent Service Account" \
        --project="$PROJECT_ID"
    success "Service account created: $SERVICE_ACCOUNT"
else
    success "Service account already exists: $SERVICE_ACCOUNT"
fi

# ── Grant IAM Roles ──
IAM_ROLES=(
    "roles/aiplatform.user"
    "roles/logging.logWriter"
    "roles/cloudtrace.agent"
)

for role in "${IAM_ROLES[@]}"; do
    info "Granting $role ..."
    gcloud projects add-iam-policy-binding "$PROJECT_ID" \
        --member="serviceAccount:$SERVICE_ACCOUNT" \
        --role="$role" \
        --quiet > /dev/null 2>&1
    success "$role granted."
done

echo ""
success "Service account is ready with all required permissions!"

ask_continue


# =============================================================================
#  STEP 6 — Verify Project Structure
# =============================================================================
header "Step 6 of 7 — Verify Project Structure"

echo ""
info "Before deploying, let's verify your project has the correct files."
echo ""
echo "  Expected structure:"
echo ""
echo "  blog-writer/"
echo "  ├── .env                             ← Created in Step 3"
echo "  ├── requirements.txt                 ← Dependencies"
echo "  ├── blogger_agent/"
echo "  │   ├── __init__.py                  ← Exports root_agent"
echo "  │   ├── agent.py                     ← Main orchestrator agent"
echo "  │   ├── agent_utils.py               ← Shared utilities"
echo "  │   ├── config.py                    ← Model configuration"
echo "  │   ├── tools.py                     ← Custom tools"
echo "  │   ├── validation_checkers.py       ← Loop validation logic"
echo "  │   └── sub_agents/"
echo "  │       ├── __init__.py"
echo "  │       ├── information_agent.py     ← Research agent"
echo "  │       ├── blog_planner.py          ← Outline agent"
echo "  │       ├── blog_writer.py           ← Writing agent"
echo "  │       ├── blog_editor.py           ← Editing agent"
echo "  │       └── social_media_writer.py   ← Social media agent"
echo ""

# Verify critical files
MISSING=0
REQUIRED_FILES=(
    "$SCRIPT_DIR/.env"
    "$SCRIPT_DIR/requirements.txt"
    "$SCRIPT_DIR/blogger_agent/__init__.py"
    "$SCRIPT_DIR/blogger_agent/agent.py"
    "$SCRIPT_DIR/blogger_agent/config.py"
    "$SCRIPT_DIR/blogger_agent/tools.py"
    "$SCRIPT_DIR/blogger_agent/validation_checkers.py"
    "$SCRIPT_DIR/blogger_agent/agent_utils.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/__init__.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/information_agent.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/blog_planner.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/blog_writer.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/blog_editor.py"
    "$SCRIPT_DIR/blogger_agent/sub_agents/social_media_writer.py"
)

for f in "${REQUIRED_FILES[@]}"; do
    BASENAME=$(echo "$f" | sed "s|$SCRIPT_DIR/||")
    if [ -f "$f" ]; then
        success "$BASENAME"
    else
        fail "$BASENAME  ← MISSING!"
        MISSING=$((MISSING + 1))
    fi
done

echo ""
if [ "$MISSING" -gt 0 ]; then
    fail "$MISSING required file(s) missing. Please fix before deploying."
    exit 1
fi

success "All required files present!"

ask_continue


# =============================================================================
#  STEP 7 — Deploy to Cloud Run
# =============================================================================
header "Step 7 of 7 — Deploy to Cloud Run"

echo ""
info "This is the final step. The ADK CLI will:"
echo ""
echo "    1. Package the blogger_agent source code"
echo "    2. Build a Docker container image via Cloud Build"
echo "    3. Push the image to Artifact Registry"
echo "    4. Deploy the container as a Cloud Run service"
echo "    5. Include the ADK Web UI for browser-based interaction"
echo ""
echo -e "  ${BOLD}Deployment method:${NC}"
echo ""

# ── Determine deployment method ──
DEPLOY_METHOD=""
if command -v uvx &> /dev/null; then
    DEPLOY_METHOD="uvx"
    info "Found uvx — will use: uvx --from google-adk==$ADK_VERSION adk deploy cloud_run"
elif command -v uv &> /dev/null; then
    DEPLOY_METHOD="uvx"
    info "Found uv — will use: uvx --from google-adk==$ADK_VERSION adk deploy cloud_run"
elif command -v adk &> /dev/null; then
    DEPLOY_METHOD="adk"
    info "Found adk in PATH — will use: adk deploy cloud_run"
elif [ -f "$SCRIPT_DIR/.venv/bin/adk" ]; then
    DEPLOY_METHOD="venv_adk"
    info "Found adk in .venv — will use: .venv/bin/adk deploy cloud_run"
else
    DEPLOY_METHOD="install"
    warn "Neither uvx nor adk found."
    info "Will install uv, then use uvx to deploy."
fi

echo ""
echo "  Deploy command will run:"
echo "    adk deploy cloud_run \\"
echo "      --project=$PROJECT_ID \\"
echo "      --region=$REGION \\"
echo "      --service_name=$SERVICE_NAME \\"
echo "      --with_ui \\"
echo "      . \\"
echo "      -- \\"
echo "      --labels=app=blog-writer-agent \\"
echo "      --service-account=$SERVICE_ACCOUNT"
echo ""
warn "First deployment takes approximately 3–5 minutes."
warn "You may be prompted to create an Artifact Registry repo (type Y)."
warn "You may be prompted to allow unauthenticated access (type y for testing)."

ask_continue

echo ""
info "Deploying now... please wait."
echo ""

cd "$SCRIPT_DIR"

# ── Run deployment based on available method ──
DEPLOY_EXIT=0

if [ "$DEPLOY_METHOD" == "uvx" ]; then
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
    DEPLOY_EXIT=$?

elif [ "$DEPLOY_METHOD" == "adk" ]; then
    adk deploy cloud_run \
        --project="$PROJECT_ID" \
        --region="$REGION" \
        --service_name="$SERVICE_NAME" \
        --with_ui \
        . \
        -- \
        --labels="app=blog-writer-agent" \
        --service-account="$SERVICE_ACCOUNT"
    DEPLOY_EXIT=$?

elif [ "$DEPLOY_METHOD" == "venv_adk" ]; then
    "$SCRIPT_DIR/.venv/bin/adk" deploy cloud_run \
        --project="$PROJECT_ID" \
        --region="$REGION" \
        --service_name="$SERVICE_NAME" \
        --with_ui \
        . \
        -- \
        --labels="app=blog-writer-agent" \
        --service-account="$SERVICE_ACCOUNT"
    DEPLOY_EXIT=$?

elif [ "$DEPLOY_METHOD" == "install" ]; then
    info "Installing uv..."
    pip install uv --quiet 2>/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh
    # Reload PATH to pick up uv/uvx
    export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

    if command -v uvx &> /dev/null; then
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
        DEPLOY_EXIT=$?
    else
        # Last resort: install adk into venv and deploy
        info "uvx still not found. Installing google-adk into venv..."
        if [ -f "$SCRIPT_DIR/.venv/bin/activate" ]; then
            source "$SCRIPT_DIR/.venv/bin/activate"
        fi
        pip install "google-adk==${ADK_VERSION}" --quiet
        adk deploy cloud_run \
            --project="$PROJECT_ID" \
            --region="$REGION" \
            --service_name="$SERVICE_NAME" \
            --with_ui \
            . \
            -- \
            --labels="app=blog-writer-agent" \
            --service-account="$SERVICE_ACCOUNT"
        DEPLOY_EXIT=$?
    fi
fi


# =============================================================================
#  Result
# =============================================================================
if [ "$DEPLOY_EXIT" -ne 0 ]; then
    echo ""
    echo -e "${RED}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${RED}║                                                              ║${NC}"
    echo -e "${RED}║   ✖  Deployment Failed!                                      ║${NC}"
    echo -e "${RED}║                                                              ║${NC}"
    echo -e "${RED}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    fail "The deploy command exited with code $DEPLOY_EXIT."
    echo ""
    echo "  Troubleshooting:"
    echo ""
    echo "    1. Make sure you are authenticated:"
    echo "       gcloud auth login && gcloud auth application-default login"
    echo ""
    echo "    2. Make sure billing is enabled on project: $PROJECT_ID"
    echo ""
    echo "    3. Try deploying manually:"
    echo "       source .venv/bin/activate"
    echo "       adk deploy cloud_run --project=$PROJECT_ID --region=$REGION --service_name=$SERVICE_NAME --with_ui ."
    echo ""
    exit 1
fi

# ── Success ──
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║                                                              ║${NC}"
echo -e "${GREEN}║   ✅  Blog Writer Agent — Deployment Successful!             ║${NC}"
echo -e "${GREEN}║                                                              ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""

# ── Fetch and display the Service URL ──
info "Fetching your service URL..."
echo ""

SERVICE_URL=$(gcloud run services describe "$SERVICE_NAME" \
    --region="$REGION" \
    --format="value(status.url)" \
    --project="$PROJECT_ID" 2>/dev/null)

if [ -n "$SERVICE_URL" ]; then
    echo -e "  ┌──────────────────────────────────────────────────────────┐"
    echo -e "  │                                                          │"
    echo -e "  │  ${BOLD}🌐 Your Blog Writer Agent is live at:${NC}                   │"
    echo -e "  │                                                          │"
    echo -e "  │  ${CYAN}${BOLD}  $SERVICE_URL${NC}"
    echo -e "  │                                                          │"
    echo -e "  │  Open this URL in your browser to start writing blogs!   │"
    echo -e "  │                                                          │"
    echo -e "  └──────────────────────────────────────────────────────────┘"
    echo ""

    # Save URL to .env
    if ! grep -q "SERVICE_URL" "$ENV_FILE" 2>/dev/null; then
        echo "" >> "$ENV_FILE"
        echo "# Deployed Service URL" >> "$ENV_FILE"
        echo "SERVICE_URL=$SERVICE_URL" >> "$ENV_FILE"
        success "Service URL saved to .env"
    fi
else
    warn "Could not fetch service URL automatically."
    echo ""
    echo "  Run this command to get it:"
    echo "    gcloud run services describe $SERVICE_NAME --region=$REGION --format='value(status.url)'"
    echo ""
fi

echo ""
echo "  ─────────────────────────────────────────────────"
echo ""
echo "  Useful commands:"
echo ""
echo "    # View service URL"
echo "    gcloud run services describe $SERVICE_NAME --region=$REGION --format='value(status.url)'"
echo ""
echo "    # View logs"
echo "    gcloud run services logs read $SERVICE_NAME --region=$REGION --limit=50"
echo ""
echo "    # Re-deploy after code changes"
echo "    ./deploy.sh"
echo ""
echo "    # Delete the deployment"
echo "    gcloud run services delete $SERVICE_NAME --region=$REGION"
echo ""
echo "    # Delete the service account"
echo "    gcloud iam service-accounts delete $SERVICE_ACCOUNT --project=$PROJECT_ID"
echo ""
echo -e "  ${DIM}Configuration saved in: $ENV_FILE${NC}"
echo ""
