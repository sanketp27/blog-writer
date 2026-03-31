#!/bin/bash
set -e

# =============================================================================
#  Blog Writer Agent — Project Setup Script
# =============================================================================
#  This script sets up the full development environment for the blog-writer
#  project. It handles:
#    1. Google Cloud authentication & project configuration
#    2. Enabling required GCP APIs
#    3. Python virtual environment creation
#    4. Dependency installation
#    5. Environment variable configuration (.env file)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$SCRIPT_DIR/.venv"
ENV_FILE="$SCRIPT_DIR/.env"
REQ_FILE="$SCRIPT_DIR/requirements.txt"

# --- Colors for output ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

info()    { echo -e "${CYAN}[INFO]${NC}  $1"; }
success() { echo -e "${GREEN}[  OK]${NC}  $1"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $1"; }
error()   { echo -e "${RED}[FAIL]${NC}  $1"; }

# ─────────────────────────────────────────────────────────────────────────────
# Step 1: Google Cloud Configuration
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo "  Step 1/5 — Google Cloud Configuration"
echo "============================================"

# Check if gcloud is installed
if ! command -v gcloud &> /dev/null; then
    error "gcloud CLI is not installed."
    echo "  Install it from: https://cloud.google.com/sdk/docs/install"
    exit 1
fi
success "gcloud CLI found."

# Get or set project ID
PROJECT_ID=$(gcloud config get-value project 2>/dev/null)

if [ -z "$PROJECT_ID" ] || [ "$PROJECT_ID" == "(unset)" ]; then
    warn "No Google Cloud project is set."
    read -p "  Enter your Google Cloud Project ID: " PROJECT_ID
    if [ -z "$PROJECT_ID" ]; then
        error "Project ID cannot be empty."
        exit 1
    fi
    gcloud config set project "$PROJECT_ID"
fi
success "Using Google Cloud Project: $PROJECT_ID"

# Check authentication
ACCOUNT=$(gcloud config get-value account 2>/dev/null)
if [ -z "$ACCOUNT" ] || [ "$ACCOUNT" == "(unset)" ]; then
    warn "Not authenticated. Starting gcloud auth login..."
    gcloud auth login
    gcloud auth application-default login
else
    success "Authenticated as: $ACCOUNT"
fi

# ─────────────────────────────────────────────────────────────────────────────
# Step 2: Enable Required APIs
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo "  Step 2/5 — Enabling Required GCP APIs"
echo "============================================"

REQUIRED_APIS=(
    "aiplatform.googleapis.com"         # Vertex AI (model serving)
    "generativelanguage.googleapis.com" # Gemini / Generative AI
    "customsearch.googleapis.com"       # Google Custom Search (google_search tool)
)

for api in "${REQUIRED_APIS[@]}"; do
    info "Enabling $api ..."
    gcloud services enable "$api" --project="$PROJECT_ID" --quiet
    success "$api enabled."
done

# ─────────────────────────────────────────────────────────────────────────────
# Step 3: Python Virtual Environment
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo "  Step 3/5 — Python Virtual Environment"
echo "============================================"

# Check Python version
PYTHON_CMD=""
for cmd in python3.12 python3.11 python3.10 python3; do
    if command -v "$cmd" &> /dev/null; then
        PY_VERSION=$("$cmd" --version 2>&1 | grep -oP '\d+\.\d+')
        PY_MAJOR=$(echo "$PY_VERSION" | cut -d. -f1)
        PY_MINOR=$(echo "$PY_VERSION" | cut -d. -f2)
        if [ "$PY_MAJOR" -eq 3 ] && [ "$PY_MINOR" -ge 10 ] && [ "$PY_MINOR" -le 12 ]; then
            PYTHON_CMD="$cmd"
            break
        fi
    fi
done

if [ -z "$PYTHON_CMD" ]; then
    error "Python 3.10–3.12 is required but not found."
    echo "  Install a compatible version: https://www.python.org/downloads/"
    exit 1
fi
success "Found $($PYTHON_CMD --version)"

if [ -d "$VENV_DIR" ]; then
    success "Virtual environment already exists at $VENV_DIR"
else
    info "Creating virtual environment..."
    "$PYTHON_CMD" -m venv "$VENV_DIR"
    success "Virtual environment created at $VENV_DIR"
fi

# Activate venv
# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"
success "Virtual environment activated."

# ─────────────────────────────────────────────────────────────────────────────
# Step 4: Install Dependencies
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo "  Step 4/5 — Installing Dependencies"
echo "============================================"

info "Upgrading pip..."
pip install --upgrade pip --quiet

if [ -f "$REQ_FILE" ]; then
    info "Installing from requirements.txt..."
    pip install -r "$REQ_FILE" --quiet
    success "requirements.txt dependencies installed."
else
    warn "requirements.txt not found. Installing core dependencies from pyproject.toml..."
    pip install -e "." --quiet
    success "Core dependencies installed."
fi

# Install LangChain community tools (needed by information_agent for Wikipedia)
info "Installing langchain-community and wikipedia..."
pip install langchain-community wikipedia --quiet
success "LangChain community tools installed."

# ─────────────────────────────────────────────────────────────────────────────
# Step 5: Environment Configuration (.env)
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo "  Step 5/5 — Environment Configuration"
echo "============================================"

if [ -f "$ENV_FILE" ]; then
    warn ".env file already exists. Skipping creation."
    info "To regenerate, delete $ENV_FILE and re-run this script."
else
    cat <<EOF > "$ENV_FILE"
# ─── Blog Writer Agent — Environment Variables ──────────────────────
# Generated by setup.sh on $(date '+%Y-%m-%d %H:%M:%S')

# Google Cloud / Vertex AI
GOOGLE_CLOUD_PROJECT=$PROJECT_ID
GOOGLE_CLOUD_LOCATION=global
GOOGLE_GENAI_USE_VERTEXAI=True
EOF
    success "Created $ENV_FILE"
fi

# ─────────────────────────────────────────────────────────────────────────────
# Done!
# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo -e "  ${GREEN}✅ Setup Complete!${NC}"
echo "============================================"
echo ""
echo "  Project:   $PROJECT_ID"
echo "  Python:    $($PYTHON_CMD --version)"
echo "  Venv:      $VENV_DIR"
echo "  Env File:  $ENV_FILE"
echo ""
echo "  To activate the virtual environment:"
echo "    source $VENV_DIR/bin/activate"
echo ""
echo "  To run the agent:"
echo "    adk web blogger_agent"
echo ""
