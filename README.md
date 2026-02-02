# AI-Q GSI Blueprint

Full NVIDIA AI-Q + RAG stack on a single L40S (48GB VRAM) using hosted NIM APIs for all heavy compute.

This blueprint deploys the complete pipeline — document ingestion, embedding, vector search, retrieval-augmented generation, and agentic research — in **9 containers** with only **~4-6GB local VRAM** (Milvus GPU). All LLM inference, embedding, reranking, and OCR runs on hosted NVIDIA APIs.

## Architecture

```
L40S Brev Instance (48GB VRAM, ~$1.49/hr)
┌─────────────────────────────────────────────────────────────┐
│                                                             │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌───────────┐  │
│  │  etcd    │  │  minio   │  │  redis   │  │  Milvus   │  │
│  │  (CPU)   │  │  (CPU)   │  │  (CPU)   │  │  GPU ~4GB │  │
│  │          │  │  :9010   │  │  :6379   │  │  :19530   │  │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └─────┬─────┘  │
│       └──────────────┴─────────────┴──────────────┘         │
│                         │                                   │
│  ┌──────────────────────┴───────────────────────────────┐   │
│  │              DOCUMENT INGESTION                       │   │
│  │  ┌────────────────┐     ┌─────────────────────────┐  │   │
│  │  │  nv-ingest     │────>│  ingestor-server        │  │   │
│  │  │  :7670         │     │  :8082                   │  │   │
│  │  │  OCR, YOLOX    │     │  embed + store in Milvus │  │   │
│  │  │  (hosted APIs) │     │  (hosted embedding API)  │  │   │
│  │  └────────────────┘     └─────────────────────────┘  │   │
│  └──────────────────────────────────────────────────────┘   │
│                         │                                   │
│  ┌──────────────────────┴───────────────────────────────┐   │
│  │              RAG + AGENTIC RESEARCH                    │   │
│  │  ┌────────────────┐     ┌─────────────────────────┐  │   │
│  │  │  rag-server    │────>│  aira-backend           │  │   │
│  │  │  :8081         │     │  :3838                   │  │   │
│  │  │  retrieve +    │     │  5-step agentic loop:    │  │   │
│  │  │  rerank + LLM  │     │  plan→search→write→     │  │   │
│  │  │  (hosted APIs) │     │  reflect→refine          │  │   │
│  │  └────────────────┘     └───────────┬─────────────┘  │   │
│  └──────────────────────────────────────┤               │   │
│                                         │                   │
│  ┌──────────────────────────────────────┴───────────────┐   │
│  │  aira-frontend  :3000                                 │   │
│  │  React UI — collections, reports, Q&A                 │   │
│  └──────────────────────────────────────────────────────┘   │
│                                                             │
└─────────────────────────────────────────────────────────────┘
         │
         ▼  All inference calls
  integrate.api.nvidia.com/v1
  ├── meta/llama-3.3-70b-instruct        (report writing)
  ├── nvidia/llama-3.3-nemotron-super-49b-v1.5  (reasoning)
  ├── nvidia/llama-3.2-nv-embedqa-1b-v2  (embedding)
  ├── nvidia/llama-3.2-nv-rerankqa-1b-v2 (reranking)
  ├── baidu/paddleocr                    (OCR)
  └── nvidia/nemoretriever-page-elements-v2  (page extraction)
```

## Quick Start

### Prerequisites

- Docker with NVIDIA GPU support (`nvidia-docker2` or Docker >= 24.0 with CDI)
- NVIDIA GPU with >= 8GB VRAM (L40S recommended)
- NVIDIA API key from [build.nvidia.com](https://build.nvidia.com)

### Deploy

```bash
git clone https://github.com/QbitLoop/aiq-gsi-blueprint.git
cd aiq-gsi-blueprint

# Set up secrets
cp .env.example .env
# Edit .env with your NVIDIA API key

# Deploy all 9 services
bash scripts/setup.sh
```

### Ingest Documents

```bash
# Place PDFs in data/gsi-documents/
cp /path/to/your/documents/*.pdf data/gsi-documents/

# Ingest into a collection
bash scripts/ingest-documents.sh GSI_Partner_Enablement ./data/gsi-documents/
```

### Verify

```bash
bash scripts/health-check.sh
```

### Access

| Service | URL | Purpose |
|---------|-----|---------|
| Frontend | http://localhost:3000 | React UI for research |
| AIRA Backend | http://localhost:3838 | Agentic research API |
| RAG Server | http://localhost:8081 | Retrieval + generation |
| Ingestor | http://localhost:8082 | Document upload + embedding |
| Milvus | http://localhost:19530 | Vector database |
| MinIO Console | http://localhost:9011 | Object storage UI |

## GSI Collections

Three pre-configured collections for GSI partner enablement:

| Collection | Topic | Use Case |
|------------|-------|----------|
| `GSI_Partner_Enablement` | AI Practice Launch | NPN tiers, Blueprint POCs, CoE setup, go-to-market |
| `GSI_Competitive_Analysis` | NVIDIA vs Hyperscalers | NIM vs Azure AI vs Bedrock vs Vertex AI |
| `Production_Readiness_Guide` | POC to Production | Token drift, NIM Operator 3.0, Guardrails, RAGAS |

## How It Works

### The Hosted NIM API Pattern

Setting `*_SERVERURL=""` in the RAG Blueprint env vars routes all inference to `integrate.api.nvidia.com`. This is the recommended approach for GSI POCs:

1. **Prove the pipeline** with hosted APIs (no hardware commitment)
2. **Measure token economics** and latency baselines
3. **Graduate to DGX** when ready for production throughput

### Document Flow

```
PDF → nv-ingest (PaddleOCR + YOLOX via hosted APIs)
    → ingestor-server (embedding via hosted API)
    → Milvus GPU (cuVS-accelerated vector storage)
```

### Research Flow (5-Step Agentic Loop)

```
User query
  → PLAN (Nemotron 49B: decompose into research queries)
  → SEARCH (RAG from Milvus + optional Tavily web fallback)
  → WRITE (Llama 70B: synthesize into cited report)
  → REFLECT (Nemotron 49B: identify gaps)
  → REFINE (loop back with new queries)
```

## Services

| Service | Image | Port | Resources |
|---------|-------|------|-----------|
| etcd | `quay.io/coreos/etcd:v3.5.18` | internal | CPU |
| minio | `minio/minio:RELEASE.2024-09-22` | 9010 | CPU |
| milvus | `milvusdb/milvus:v2.5.4-gpu` | 19530 | GPU ~4GB |
| redis | `redis/redis-stack:7.2.0-v13` | 6379 | CPU |
| nv-ingest | `nvcr.io/.../nv-ingest:25.3.1` | 7670 | CPU (hosted APIs) |
| ingestor-server | `nvcr.io/.../ingestor-server:2.0.0` | 8082 | CPU (hosted APIs) |
| rag-server | `nvcr.io/.../rag-server:2.0.0` | 8081 | CPU (hosted APIs) |
| aira-backend | `nvcr.io/.../aira-backend:v1.2.0` | 3838 | CPU (hosted APIs) |
| aira-frontend | `nvcr.io/.../aira-frontend:v1.2.0` | 3000 | CPU |

## Configuration

### Environment Files

| File | Purpose |
|------|---------|
| `.env` | Secrets (API keys) — not committed |
| `hosted.env` | NIM API routing config — source before compose |
| `configs/aira/gsi-hosted-config.yml` | AIRA agent config (models, collections) |
| `configs/rag/prompt.yaml` | RAG server prompt templates |

### Key Environment Variables

| Variable | Default | Purpose |
|----------|---------|---------|
| `NVIDIA_API_KEY` | (required) | All hosted NIM API calls |
| `NGC_API_KEY` | (required) | NGC container registry login |
| `TAVILY_API_KEY` | (optional) | Web search fallback |
| `APP_LLM_SERVERURL` | `""` | Empty = hosted API |
| `APP_EMBEDDINGS_SERVERURL` | `""` | Empty = hosted API |
| `APP_RANKING_SERVERURL` | `""` | Empty = hosted API |

## Troubleshooting

### Milvus fails to start
```bash
# Check GPU access
nvidia-smi
# Check etcd/minio are healthy first
docker logs etcd
docker logs minio
# Then check milvus
docker logs milvus
```

### nv-ingest upload fails
```bash
# Verify hosted API access
curl -H "Authorization: Bearer $NVIDIA_API_KEY" \
  https://ai.api.nvidia.com/v1/cv/baidu/paddleocr
# Check nv-ingest logs
docker logs nv-ingest
```

### AIRA backend won't start
```bash
# Check config mount
docker exec aira-backend ls /app/configs/
# Check RAG connectivity
docker exec aira-backend curl http://rag-server:8081/health
# View logs
docker logs aira-backend
```

### Collections panel empty
```bash
# Check ingestor collections
curl http://localhost:8082/v1/collections
# Ingest documents first
bash scripts/ingest-documents.sh
```

### Reset everything
```bash
docker compose down -v  # Removes volumes too
bash scripts/setup.sh   # Fresh start
```

## Cost

| Resource | Cost |
|----------|------|
| Brev L40S instance | ~$1.49/hr (stop when not in use) |
| NVIDIA hosted APIs | Free tier: 1000 credits at build.nvidia.com |
| Total for a 2-hour demo session | ~$3 |

## License

Apache 2.0 — Based on [NVIDIA AI-Q Blueprint](https://github.com/NVIDIA-AI-Blueprints/aiq-research-assistant) and [NVIDIA RAG Blueprint](https://github.com/NVIDIA-AI-Blueprints/rag).
