#!/bin/bash
set -e

# ==============================
# CONFIG
# ==============================
PROJECT_ID=$(gcloud config get-value project)
REGION="asia-south1"
SERVICE_NAME="blog-writer-agent"
SA_NAME="blogger-agent-sa"
SERVICE_ACCOUNT="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
ADK_VERSION="1.28.0"

echo "Using project: $PROJECT_ID"

# ==============================
# STEP 1 — CHECK AUTH
# ==============================
echo "Checking Application Default Credentials..."

if ! gcloud auth application-default print-access-token &> /dev/null; then
    echo "❌ ADC not set. Run:"
    echo "gcloud auth application-default login"
    exit 1
fi

echo "✅ ADC OK"

# ==============================
# STEP 2 — ENABLE APIs
# ==============================
echo "Enabling required APIs..."

gcloud services enable \
  aiplatform.googleapis.com \
  generativelanguage.googleapis.com \
  run.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com \
  customsearch.googleapis.com \
  --quiet

echo "✅ APIs enabled"

# ==============================
# STEP 3 — CREATE SERVICE ACCOUNT
# ==============================
echo "Setting up service account..."

if ! gcloud iam service-accounts list \
    --filter="email=$SERVICE_ACCOUNT" \
    --format="value(email)" | grep -q "$SERVICE_ACCOUNT"; then

    gcloud iam service-accounts create "$SA_NAME" \
        --display-name="Blog Writer Agent SA"
fi

# Grant roles
for role in \
  roles/aiplatform.user \
  roles/logging.logWriter \
  roles/cloudtrace.agent
do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:$SERVICE_ACCOUNT" \
    --role="$role" \
    --quiet
done

echo "✅ Service account ready"

# ==============================
# STEP 4 — DEPLOY
# ==============================
echo "Deploying to Cloud Run..."

# Priority: uvx → venv → global adk

if command -v uvx &> /dev/null; then
    echo "Using uvx..."
    uvx --from "google-adk==${ADK_VERSION}" \
      adk deploy cloud_run \
        --project="$PROJECT_ID" \
        --region="$REGION" \
        --service_name="$SERVICE_NAME" \
        --with_ui \
        . \
        -- \
        --service-account="$SERVICE_ACCOUNT"

elif [ -f ".venv/bin/adk" ]; then
    echo "Using .venv adk..."
    source .venv/bin/activate
    .venv/bin/adk deploy cloud_run \
        --project="$PROJECT_ID" \
        --region="$REGION" \
        --service_name="$SERVICE_NAME" \
        --with_ui \
        . \
        -- \
        --service-account="$SERVICE_ACCOUNT"

elif command -v adk &> /dev/null; then
    echo "Using global adk..."
    adk deploy cloud_run \
        --project="$PROJECT_ID" \
        --region="$REGION" \
        --service_name="$SERVICE_NAME" \
        --with_ui \
        . \
        -- \
        --service-account="$SERVICE_ACCOUNT"

else
    echo "❌ No deployment method found."
    echo "Install one of:"
    echo "pip install google-adk"
    echo "pip install uv"
    exit 1
fi

# ==============================
# STEP 5 — VERIFY
# ==============================
echo "Fetching service URL..."

SERVICE_URL=$(gcloud run services describe "$SERVICE_NAME" \
    --region="$REGION" \
    --format="value(status.url)" 2>/dev/null)

if [ -z "$SERVICE_URL" ]; then
    echo "❌ Deployment failed or service not found"
    exit 1
fi

echo ""
echo "✅ DEPLOYMENT SUCCESSFUL"
echo "🌐 URL: $SERVICE_URL"
echo ""