# GSI Documents for Ingestion

Place documents here for ingestion into the RAG pipeline.

## Recommended Documents

| Document | Description |
|----------|-------------|
| NVIDIA Partner Network guides | NPN tiers, certification paths |
| GTC session summaries | Deloitte, Accenture, Capital One case studies |
| AI-Q Blueprint documentation | Architecture, deployment, API reference |
| GSI competitive intelligence | NVIDIA vs hyperscaler comparisons |
| NIM deployment guides | Hardware sizing, production patterns |

## Supported Formats

- PDF (extracted via PaddleOCR + page element detection)
- Text files
- Markdown files

## Ingestion

After placing documents here, run:

```bash
bash scripts/ingest-documents.sh GSI_Partner_Enablement ./data/gsi-documents/
```

The script will:
1. Create a Milvus collection (if it doesn't exist)
2. Upload documents to nv-ingest for extraction
3. Embed and store chunks in Milvus
4. Report ingestion status
