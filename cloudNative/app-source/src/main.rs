use sqlx::{PgPool, postgres::PgPoolOptions};
use tracing_subscriber;
use dotenv::dotenv;


mod models;
mod routes;
mod keycloak;

#[tokio::main]
async fn main() {
    // Load environment variables from .env file
    dotenv().ok();
    
    tracing_subscriber::fmt()
        .with_env_filter("info")
        .init();

    let pool = init_db().await;
    let app = routes::create_router(pool);

    let addr = "0.0.0.0:3000";
    tracing::info!("Server running on http://{}", addr);
    
    axum::Server::bind(&addr.parse().unwrap())
        .serve(app.into_make_service())
        .await
        .unwrap();
}

async fn init_db() -> PgPool {
    let db_url = std::env::var("DATABASE_URL")
        .expect("DATABASE_URL must be set in the environment");

    println!("Connecting to database: {}", db_url);
    
    // Try to connect with retries
    let mut retries = 5;
    let pool = loop {
        match PgPoolOptions::new()
            .max_connections(5)
            .connect(&db_url)
            .await
        {
            Ok(pool) => break pool,
            Err(e) => {
                retries -= 1;
                if retries == 0 {
                    panic!("Failed to connect to DB after retries: {}", e);
                }
                println!("Failed to connect, retrying... ({} retries left): {}", retries, e);
                tokio::time::sleep(tokio::time::Duration::from_secs(3)).await;
            }
        }
    };
    
    println!("Connected to database successfully!");
    sqlx::migrate!("./migrations").run(&pool).await.expect("Migration failed");
    println!("Database migrations completed!");
    pool
} 