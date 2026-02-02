#!/bin/bash
# =============================================================================
# AI-Q GSI Blueprint — One-Command Deploy
# Deploys the full 9-service stack on a single L40S (48GB VRAM)
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$PROJECT_DIR"

echo "============================================="
echo "  AI-Q GSI Blueprint — Full Stack Deploy"
echo "============================================="
echo ""

# -------------------------------------------------------------------------
# Step 1: Check environment
# -------------------------------------------------------------------------
echo "[1/6] Checking environment..."

if [ -z "$NVIDIA_API_KEY" ] && [ ! -f .env ]; then
    echo "ERROR: No NVIDIA_API_KEY found."
    echo ""
    echo "Option A: Set environment variable"
    echo "  export NVIDIA_API_KEY=nvapi-YOUR-KEY"
    echo "  export NGC_API_KEY=nvapi-YOUR-KEY"
    echo ""
    echo "Option B: Create .env file"
    echo "  cp .env.example .env"
    echo "  # Edit .env with your keys"
    exit 1
fi

# Source .env if it exists
if [ -f .env ]; then
    set -a
    source .env
    set +a
    echo "  Loaded .env file"
fi

# Source hosted.env for NIM API routing
if [ -f hosted.env ]; then
    source hosted.env
    echo "  Loaded hosted.env (NIM API routing)"
fi

if [ -z "$NVIDIA_API_KEY" ]; then
    echo "ERROR: NVIDIA_API_KEY still not set after loading .env"
    exit 1
fi

echo "  NVIDIA_API_KEY: set"
echo "  NGC_API_KEY: ${NGC_API_KEY:+set}${NGC_API_KEY:-NOT SET (using NVIDIA_API_KEY)}"
NGC_API_KEY="${NGC_API_KEY:-$NVIDIA_API_KEY}"
export NGC_API_KEY
echo ""

# -------------------------------------------------------------------------
# Step 2: Check Docker and GPU
# -------------------------------------------------------------------------
echo "[2/6] Checking Docker and GPU..."

if ! command -v docker &> /dev/null; then
    echo "ERROR: Docker not found. Install Docker first."
    exit 1
fi
echo "  Docker: $(docker --version | head -1)"

if ! docker compose version &> /dev/null; then
    echo "ERROR: Docker Compose V2 not found."
    exit 1
fi
echo "  Docker Compose: $(docker compose version --short)"

if command -v nvidia-smi &> /dev/null; then
    GPU_NAME=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1)
    GPU_MEM=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader 2>/dev/null | head -1)
    echo "  GPU: $GPU_NAME ($GPU_MEM)"
else
    echo "  WARNING: nvidia-smi not found. Milvus GPU may not work."
    echo "  (Non-GPU Milvus will fall back to CPU search)"
fi
echo ""

# -------------------------------------------------------------------------
# Step 3: NGC Container Registry login
# -------------------------------------------------------------------------
echo "[3/6] Logging into NGC Container Registry..."
echo "$NGC_API_KEY" | docker login nvcr.io -u '$oauthtoken' --password-stdin 2>/dev/null
echo "  NGC login successful"
echo ""

# -------------------------------------------------------------------------
# Step 4: Pull container images
# -------------------------------------------------------------------------
echo "[4/6] Pulling container images..."
echo "  This may take several minutes on first run."
echo ""

images=(
    "milvusdb/milvus:v2.5.4-gpu"
    "quay.io/coreos/etcd:v3.5.18"
    "minio/minio:RELEASE.2024-09-22T00-33-43Z"
    "redis/redis-stack:7.2.0-v13"
    "nvcr.io/nvidia/nemo-microservices/nv-ingest:25.3.1"
    "nvcr.io/nvidia/blueprint/ingestor-server:2.0.0"
    "nvcr.io/nvidia/blueprint/rag-server:2.0.0"
    "nvcr.io/nvidia/blueprint/aira-backend:v1.2.0"
    "nvcr.io/nvidia/blueprint/aira-frontend:v1.2.0"
)

for img in "${images[@]}"; do
    echo "  Pulling: $img"
    docker pull "$img" 2>&1 | tail -1
done
echo ""

# -------------------------------------------------------------------------
# Step 5: Create volumes and start services
# -------------------------------------------------------------------------
echo "[5/6] Starting all 9 services..."
docker compose up -d
echo ""

# -------------------------------------------------------------------------
# Step 6: Health check
# -------------------------------------------------------------------------
echo "[6/6] Waiting for services to start..."
echo ""

# Wait for Milvus first (depends on etcd + minio)
echo "  Waiting for Milvus..."
for i in $(seq 1 60); do
    if curl -sf http://localhost:9091/healthz &>/dev/null; then
        echo "  Milvus: healthy"
        break
    fi
    if [ "$i" -eq 60 ]; then
        echo "  WARNING: Milvus not ready after 120s (check: docker logs milvus)"
    fi
    sleep 2
done

# Wait for rag-server
echo "  Waiting for rag-server..."
for i in $(seq 1 30); do
    if curl -sf http://localhost:8081/health &>/dev/null; then
        echo "  rag-server: healthy"
        break
    fi
    if [ "$i" -eq 30 ]; then
        echo "  WARNING: rag-server not ready (check: docker logs rag-server)"
    fi
    sleep 2
done

# Wait for AIRA backend
echo "  Waiting for AIRA backend..."
for i in $(seq 1 45); do
    if curl -sf http://localhost:3838/aiqhealth 2>/dev/null | grep -qi "ok"; then
        echo "  AIRA backend: healthy"
        break
    fi
    if [ "$i" -eq 45 ]; then
        echo "  WARNING: AIRA backend not ready (check: docker logs aira-backend)"
    fi
    sleep 2
done

echo ""

# -------------------------------------------------------------------------
# Summary
# -------------------------------------------------------------------------
IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo 'localhost')

echo "============================================="
echo "  AI-Q GSI Blueprint — DEPLOYED"
echo "============================================="
echo ""
echo "  Frontend:        http://${IP}:3000"
echo "  AIRA Backend:    http://${IP}:3838"
echo "  RAG Server:      http://${IP}:8081"
echo "  Ingestor:        http://${IP}:8082"
echo "  nv-ingest:       http://${IP}:7670"
echo "  Milvus:          http://${IP}:19530"
echo "  MinIO Console:   http://${IP}:9011"
echo ""
echo "  Health Checks:"
echo "    curl http://localhost:3838/aiqhealth"
echo "    curl http://localhost:8081/health"
echo "    curl http://localhost:9091/healthz"
echo ""
echo "  Next Steps:"
echo "    1. Ingest documents:  bash scripts/ingest-documents.sh"
echo "    2. Check all services: bash scripts/health-check.sh"
echo "    3. Open frontend:     http://${IP}:3000"
echo ""
echo "  Collections: GSI_Partner_Enablement"
echo "               GSI_Competitive_Analysis"
echo "               Production_Readiness_Guide"
echo ""
echo "  Models (hosted NIM APIs):"
echo "    Nemotron Super 49B v1.5 (reasoning)"
echo "    Llama 3.3 70B Instruct (writing)"
echo "    Llama 3.2 NV EmbedQA 1B v2 (embedding)"
echo "    Llama 3.2 NV RerankQA 1B v2 (reranking)"
echo "============================================="
