use axum::{
    extract::{DefaultBodyLimit, State},
    http::StatusCode,
    response::Json,
    routing::{get, post},
    Router,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{postgres::PgPoolOptions, PgPool};
use std::env;
use tower_http::limit::RequestBodyLimitLayer;
use tracing::{error, info, warn};
use tracing_subscriber::{fmt, prelude::*, EnvFilter};

#[derive(Debug, Clone)]
struct AppState {
    db: PgPool,
}

#[derive(Debug, Deserialize, Serialize)]
struct Transfer {
    id: String,
    block_slot: i64,
    block_timestamp: i64,  // 改为 i64 来接收 Unix 时间戳
    tx_signature: Option<String>,
    from_address: String,
    to_address: String,
    mint: Option<String>,
    value: Option<String>,
    decimals: Option<i32>,
    amount: Option<f64>,
    actual_sol_amount: Option<f64>,
    direction: Option<String>,
    token_type: Option<String>,
}

#[tokio::main]
async fn main() {
    // Initialize tracing
    let log_format = env::var("LOG").unwrap_or_else(|_| "info".to_string());
    let is_json = log_format.to_lowercase() == "json";
    
    let filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new(&log_format));
    
    if is_json {
        tracing_subscriber::registry()
            .with(filter)
            .with(fmt::layer().json())
            .init();
    } else {
        tracing_subscriber::registry()
            .with(filter)
            .with(fmt::layer())
            .init();
    }
    
    // Connect to PostgreSQL
    let database_url = env::var("DATABASE_URL")
        .unwrap_or_else(|_| format!("postgres://{}@localhost/goldsky_solana", 
            env::var("USER").unwrap_or_else(|_| "postgres".to_string())));
    
    info!("Connecting to PostgreSQL...");
    let db = PgPoolOptions::new()
        .max_connections(5)
        .connect(&database_url)
        .await
        .expect("Failed to connect to PostgreSQL");
    
    // Ensure table exists
    sqlx::query(
        r#"
        CREATE TABLE IF NOT EXISTS token_transfers (
            id VARCHAR(255) PRIMARY KEY,
            block_slot BIGINT NOT NULL,
            block_timestamp TIMESTAMP NOT NULL,
            tx_signature VARCHAR(255) NOT NULL,
            from_address VARCHAR(255) NOT NULL,
            to_address VARCHAR(255) NOT NULL,
            mint VARCHAR(255),
            value VARCHAR(255),
            decimals INT,
            amount DOUBLE PRECISION,
            is_large_transfer BOOLEAN DEFAULT FALSE,
            direction VARCHAR(10),
            token_type VARCHAR(50),
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        )
        "#
    )
    .execute(&db)
    .await
    .expect("Failed to create table");
    
    info!("Database ready");
    
    let app_state = AppState { db };
    
    // Get port from environment or use default
    let port = env::var("PORT")
        .unwrap_or_else(|_| "8080".to_string())
        .parse::<u16>()
        .expect("Invalid PORT");
    
    // Build router with routes
    let app = Router::new()
        .route("/healthz", get(health_check))
        .route("/ingest", post(ingest_handler))
        .with_state(app_state)
        .layer(DefaultBodyLimit::disable())
        .layer(RequestBodyLimitLayer::new(10 * 1024 * 1024));
    
    let addr = format!("0.0.0.0:{}", port);
    let listener = tokio::net::TcpListener::bind(&addr)
        .await
        .expect("Failed to bind");
    
    info!("Server listening on {} (with PostgreSQL)", addr);
    
    axum::serve(listener, app)
        .await
        .expect("Server failed");
}

// Health check endpoint
async fn health_check() -> StatusCode {
    StatusCode::OK
}

// Main webhook handler
async fn ingest_handler(
    State(state): State<AppState>,
    body: String,
) -> (StatusCode, Json<Value>) {
    // Parse the JSON body
    let parsed: Result<Value, _> = serde_json::from_str(&body);
    
    match parsed {
        Ok(value) => {
            let mut processed = 0;
            let mut errors = 0;
            
            // Check if it's an array or single object
            let records = if let Some(array) = value.as_array() {
                array.clone()
            } else if value.is_object() {
                vec![value]
            } else {
                info!("Received non-object/array JSON, ignoring");
                return (StatusCode::OK, Json(json!({ "ok": true, "ignored": true })));
            };
            
            // Process each record
            for record_json in records {
                // Try to parse as Transfer
                match serde_json::from_value::<Transfer>(record_json.clone()) {
                    Ok(transfer) => {
                        // Save to database
                        match save_transfer(&state.db, &transfer).await {
                            Ok(_) => {
                                processed += 1;
                                
                                // Log significant transfers
                                if let Some(amount) = transfer.amount {
                                    if amount > 1000.0 {
                                        info!(
                                            "💰 Large transfer: {} {} {} -> {}",
                                            amount,
                                            transfer.token_type.as_ref().unwrap_or(&"UNKNOWN".to_string()),
                                            &transfer.from_address[..8],
                                            &transfer.to_address[..8]
                                        );
                                    }
                                }
                            }
                            Err(e) => {
                                warn!("Failed to save transfer: {}", e);
                                errors += 1;
                            }
                        }
                    }
                    Err(e) => {
                        warn!("Failed to parse transfer: {}", e);
                        // Still log the raw record for debugging
                        info!("Raw record: {}", serde_json::to_string(&record_json).unwrap_or_default());
                        errors += 1;
                    }
                }
            }
            
            info!("Processed {} records, {} errors", processed, errors);
            
            (
                StatusCode::OK,
                Json(json!({
                    "ok": true,
                    "processed": processed,
                    "errors": errors
                })),
            )
        }
        Err(e) => {
            error!("Failed to parse JSON: {}", e);
            (StatusCode::OK, Json(json!({ "ok": true, "error": "invalid json" })))
        }
    }
}

// Save transfer to database
async fn save_transfer(db: &PgPool, transfer: &Transfer) -> Result<(), sqlx::Error> {
    // Calculate if this is a large transfer (amount > 1000.0)
    let is_large_transfer = transfer.actual_sol_amount.map_or(false, |amount| amount > 1000.0);
    
    // Convert Unix timestamp to PostgreSQL timestamp
    let timestamp = chrono::DateTime::from_timestamp(transfer.block_timestamp, 0)
        .unwrap_or_else(|| chrono::Utc::now())
        .naive_utc();
    
    sqlx::query(
        r#"
        INSERT INTO token_transfers (
            id, block_slot, block_timestamp, tx_signature,
            from_address, to_address, mint, value, decimals,
            amount, is_large_transfer, direction, token_type
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
        ON CONFLICT (id) DO NOTHING
        "#
    )
    .bind(&transfer.id)
    .bind(transfer.block_slot)
    .bind(timestamp)
    .bind(transfer.tx_signature.as_ref().unwrap_or(&"".to_string()))
    .bind(&transfer.from_address)
    .bind(&transfer.to_address)
    .bind(&transfer.mint)
    .bind(&transfer.value)
    .bind(&transfer.decimals)
    .bind(transfer.actual_sol_amount)
    .bind(is_large_transfer)
    .bind(&transfer.direction)
    .bind(&transfer.token_type)
    .execute(db)
    .await?;
    
    Ok(())
}