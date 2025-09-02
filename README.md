# Goldsky Demo: Solana Mainnet → Local Rust Webhook

A minimal, production-ready demo showing how to stream Solana mainnet data to a local Rust webhook using Goldsky Mirror.

## Quick Start

### 1. Install/Update Goldsky CLI

```bash
curl https://goldsky.com | sh
```

### 2. Login to Goldsky

```bash
goldsky login
```
Paste your API token from the [Goldsky dashboard](https://app.goldsky.com).

### 3. Find Available Solana Datasets

```bash
goldsky dataset list | rg solana
```

Common datasets include:
- `solana.edge_transactions_with_instructions` - Transaction details with instruction data
- `solana.edge_token_transfers` - SPL token transfers
- `solana.edge_rewards` - Staking rewards
- `solana.edge_account_updates` - Account state changes

Pick one and copy its **exact name**.

### 4. Configure Pipeline

Edit `pipeline.yaml` and replace `DATASET_NAME` with your chosen dataset:

```yaml
dataset_name: solana.edge_transactions_with_instructions  # Example
```

To inspect the schema of your chosen dataset:
```bash
goldsky dataset get solana.edge_transactions_with_instructions
```

Adjust the SQL `SELECT` fields in the `pick_fields` transform based on available columns.

### 5. Deploy Pipeline

```bash
goldsky pipeline apply pipeline.yaml --status ACTIVE
```

Monitor the pipeline:
```bash
goldsky pipeline monitor goldsky-solana-webhook-demo
```

### 6. Run the Rust Webhook Server

```bash
cargo run --release
```

Or with custom settings:
```bash
PORT=3000 LOG=debug cargo run --release
```

### 7. Verify Data Flow

You should see JSON lines printed to stdout as new Solana blocks are processed:
```json
{"ts":"2024-01-20T10:30:45Z","record":{"id":"...","block_slot":123456789,...}}
```

Solana mainnet is very active, so you should see data within seconds. If not, try a different dataset.

## Configuration

### Environment Variables

- `PORT` - HTTP server port (default: 8080)
- `LOG` - Log level: `debug`, `info`, `warn`, `error`, or `json` for JSON formatting (default: info)

### Pipeline Options

**Backfill Historical Data:**
```yaml
start_at: earliest  # Instead of 'latest'
```
⚠️ **Warning:** Historical backfill can generate massive data volume!

**Batch Processing:**
```yaml
one_row_per_request: false  # Send multiple rows per webhook call
```

### Webhook Endpoints

- `GET /healthz` - Health check (returns 200 OK)
- `POST /ingest` - Data ingestion endpoint
  - Accepts single JSON object or array of objects
  - Returns `{"ok": true}` immediately (at-least-once delivery)
  - Max request size: 10MB

## Production Notes

1. **At-Least-Once Delivery**: The webhook may receive duplicate data. Design your data processing to be idempotent if persisting to a database.

2. **Request Handling**: The server returns 200 OK immediately to acknowledge receipt, preventing timeout/retry loops. Process data asynchronously if needed.

3. **Schema Differences**: Different Solana datasets have different schemas. Always run `goldsky dataset get <name>` to understand available fields before configuring the SQL transform.

4. **Rate Limits**: The example uses `localhost` webhook URL. For production, ensure your webhook can handle the data rate from Solana mainnet (typically 2-4 blocks/sec with varying transaction counts).

5. **Docker Ready**: The server binds to `0.0.0.0` making it container-ready. Add a simple Dockerfile if needed:
```dockerfile
FROM rust:1.75 as builder
WORKDIR /app
COPY . .
RUN cargo build --release

FROM debian:bookworm-slim
COPY --from=builder /app/target/release/goldsky_demo /usr/local/bin/
CMD ["goldsky_demo"]
```

## Troubleshooting

- **No data?** Check pipeline status: `goldsky pipeline get goldsky-solana-webhook-demo`
- **Connection errors?** Ensure your webhook is running before starting the pipeline
- **Schema errors?** Run `goldsky dataset get <dataset>` and adjust SQL fields
- **Too much data?** Use `start_at: latest` and consider filtering in SQL

## Example Datasets & Fields

### solana.edge_transactions_with_instructions
- `id`, `block_slot`, `block_timestamp`, `tx_signature`, `fee`, `status`, `instructions` (JSONB)

### solana.edge_token_transfers  
- `id`, `block_slot`, `block_timestamp`, `tx_signature`, `from_address`, `to_address`, `mint`, `value`, `decimals`

### solana.edge_rewards
- `id`, `block_slot`, `block_timestamp`, `pubkey`, `lamports`, `reward_type`

Adjust the `pick_fields` SQL transform based on your chosen dataset's actual schema.
