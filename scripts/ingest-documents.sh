#!/bin/bash
# =============================================================================
# AI-Q GSI Blueprint — Document Ingestion Helper
# Creates a collection and uploads documents to the RAG pipeline
#
# Usage:
#   bash scripts/ingest-documents.sh [COLLECTION_NAME] [DOCUMENT_DIR]
#
# Examples:
#   bash scripts/ingest-documents.sh
#   bash scripts/ingest-documents.sh GSI_Partner_Enablement ./data/gsi-documents/
#   bash scripts/ingest-documents.sh Production_Readiness_Guide ./data/prod-docs/
# =============================================================================
set -e

COLLECTION="${1:-GSI_Partner_Enablement}"
DOC_DIR="${2:-./data/gsi-documents}"
INGESTOR_URL="http://localhost:8082/v1"

echo "============================================="
echo "  Document Ingestion — $COLLECTION"
echo "============================================="
echo ""

# -------------------------------------------------------------------------
# Step 1: Check services
# -------------------------------------------------------------------------
echo "[1/4] Checking services..."

if ! curl -sf http://localhost:8082/v1/health &>/dev/null; then
    # Try alternate health endpoint
    if ! curl -sf http://localhost:8082/health &>/dev/null; then
        echo "ERROR: ingestor-server not responding at localhost:8082"
        echo "Run: docker logs ingestor-server"
        exit 1
    fi
fi
echo "  ingestor-server: reachable"

if ! curl -sf http://localhost:9091/healthz &>/dev/null; then
    echo "ERROR: Milvus not responding at localhost:9091"
    echo "Run: docker logs milvus"
    exit 1
fi
echo "  Milvus: healthy"
echo ""

# -------------------------------------------------------------------------
# Step 2: Create collection
# -------------------------------------------------------------------------
echo "[2/4] Creating collection: $COLLECTION"

CREATE_RESP=$(curl -sf -X POST "${INGESTOR_URL}/collection" \
    -H "Content-Type: application/json" \
    -d "{\"collection_name\": \"${COLLECTION}\"}" 2>&1) || true

if echo "$CREATE_RESP" | grep -qi "already exists"; then
    echo "  Collection already exists (OK)"
elif echo "$CREATE_RESP" | grep -qi "error"; then
    echo "  Warning: $CREATE_RESP"
    echo "  Continuing anyway..."
else
    echo "  Collection created: $COLLECTION"
fi
echo ""

# -------------------------------------------------------------------------
# Step 3: Upload documents
# -------------------------------------------------------------------------
echo "[3/4] Uploading documents from: $DOC_DIR"

if [ ! -d "$DOC_DIR" ]; then
    echo "ERROR: Directory not found: $DOC_DIR"
    echo "Create the directory and add PDF/text files to ingest."
    exit 1
fi

# Find uploadable files
FILES=$(find "$DOC_DIR" -type f \( -name "*.pdf" -o -name "*.txt" -o -name "*.md" \) ! -name "README.md" 2>/dev/null)

if [ -z "$FILES" ]; then
    echo "  No documents found in $DOC_DIR"
    echo "  Supported formats: .pdf, .txt, .md"
    echo ""
    echo "  Add documents to $DOC_DIR and re-run this script."
    exit 0
fi

UPLOAD_COUNT=0
FAIL_COUNT=0

while IFS= read -r file; do
    filename=$(basename "$file")
    echo "  Uploading: $filename"

    RESP=$(curl -sf -X POST "${INGESTOR_URL}/documents" \
        -H "Accept: application/json" \
        -F "collection_name=${COLLECTION}" \
        -F "file=@${file}" 2>&1) || RESP="UPLOAD_FAILED"

    if echo "$RESP" | grep -qi "error\|failed"; then
        echo "    FAILED: $RESP"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        echo "    OK"
        UPLOAD_COUNT=$((UPLOAD_COUNT + 1))
    fi
done <<< "$FILES"

echo ""
echo "  Uploaded: $UPLOAD_COUNT files"
if [ "$FAIL_COUNT" -gt 0 ]; then
    echo "  Failed: $FAIL_COUNT files"
fi
echo ""

# -------------------------------------------------------------------------
# Step 4: Verify collection
# -------------------------------------------------------------------------
echo "[4/4] Verifying collection..."

COLLECTIONS=$(curl -sf "${INGESTOR_URL}/collections" 2>/dev/null || echo "[]")
echo "  Available collections: $COLLECTIONS"
echo ""

echo "============================================="
echo "  Ingestion Complete"
echo "============================================="
echo ""
echo "  Collection: $COLLECTION"
echo "  Documents:  $UPLOAD_COUNT ingested"
echo ""
echo "  The RAG pipeline will now:"
echo "    1. Extract text via PaddleOCR (hosted API)"
echo "    2. Detect page elements via YOLOX (hosted API)"
echo "    3. Chunk and embed via NV-EmbedQA (hosted API)"
echo "    4. Store vectors in Milvus GPU (local)"
echo ""
echo "  Test search:"
echo "    curl -X POST http://localhost:8081/v1/retrieval \\"
echo "      -H 'Content-Type: application/json' \\"
echo "      -d '{\"query\": \"NPN partner tiers\", \"collection_name\": \"${COLLECTION}\"}'"
echo "============================================="
