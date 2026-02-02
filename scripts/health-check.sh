#!/bin/bash
# =============================================================================
# AI-Q GSI Blueprint — Health Check
# Verifies all 9 services are running and responsive
# =============================================================================

echo "============================================="
echo "  AI-Q GSI Blueprint — Health Check"
echo "============================================="
echo ""

PASS=0
FAIL=0
WARN=0

check_service() {
    local name="$1"
    local url="$2"
    local expected="$3"

    RESP=$(curl -sf -o /dev/null -w "%{http_code}" "$url" 2>/dev/null || echo "000")

    if [ "$RESP" = "$expected" ] || [ "$RESP" = "200" ]; then
        printf "  %-20s %s %s\n" "$name" "PASS" "(HTTP $RESP)"
        PASS=$((PASS + 1))
    elif [ "$RESP" = "000" ]; then
        printf "  %-20s %s %s\n" "$name" "FAIL" "(not reachable)"
        FAIL=$((FAIL + 1))
    else
        printf "  %-20s %s %s\n" "$name" "WARN" "(HTTP $RESP)"
        WARN=$((WARN + 1))
    fi
}

echo "  Service              Status"
echo "  ───────────────────  ──────────────"

# Vector DB tier
check_service "etcd" "http://localhost:2379/health" "200"
check_service "minio" "http://localhost:9010/minio/health/live" "200"
check_service "milvus" "http://localhost:9091/healthz" "200"

# Cache
check_service "redis" "http://localhost:6379" "000"  # Redis doesn't serve HTTP

# Check redis with redis-cli instead
if docker exec redis redis-cli ping 2>/dev/null | grep -q "PONG"; then
    printf "  %-20s %s %s\n" "redis" "PASS" "(PONG)"
    # Undo the FAIL from HTTP check
    FAIL=$((FAIL - 1))
    PASS=$((PASS + 1))
fi

# Ingestion tier
check_service "nv-ingest" "http://localhost:7670/health" "200"
check_service "ingestor-server" "http://localhost:8082/v1/health" "200"

# RAG tier
check_service "rag-server" "http://localhost:8081/health" "200"

# AIRA tier
AIRA_RESP=$(curl -sf http://localhost:3838/aiqhealth 2>/dev/null || echo "")
if echo "$AIRA_RESP" | grep -qi "ok"; then
    printf "  %-20s %s %s\n" "aira-backend" "PASS" "(OK)"
    PASS=$((PASS + 1))
else
    printf "  %-20s %s %s\n" "aira-backend" "FAIL" "(no response)"
    FAIL=$((FAIL + 1))
fi

check_service "aira-frontend" "http://localhost:3000" "200"

echo ""
echo "  ───────────────────────────────────"
echo "  Results: $PASS passed, $FAIL failed, $WARN warnings"
echo ""

# Docker container status
echo "  Container Status:"
echo "  ───────────────────  ──────────────"
docker ps --format "  {{.Names}}|{{.Status}}" 2>/dev/null | while IFS='|' read -r name status; do
    printf "  %-20s %s\n" "$name" "$status"
done

echo ""

# GPU usage
if command -v nvidia-smi &> /dev/null; then
    echo "  GPU Memory:"
    echo "  ───────────────────────────────────"
    nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader 2>/dev/null | while read -r line; do
        echo "  $line"
    done
    echo ""
fi

# Collections check
echo "  RAG Collections:"
echo "  ───────────────────────────────────"
COLLECTIONS=$(curl -sf http://localhost:8082/v1/collections 2>/dev/null || echo "  (ingestor not reachable)")
echo "  $COLLECTIONS"
echo ""

if [ "$FAIL" -gt 0 ]; then
    echo "  Some services are not healthy."
    echo "  Check logs: docker logs <container-name>"
    exit 1
else
    echo "  All services healthy."
fi
echo "============================================="
