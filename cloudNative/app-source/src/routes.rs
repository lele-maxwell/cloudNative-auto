use axum::{
    extract::State,
    http::StatusCode,
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use sqlx::PgPool;

use crate::models::{CreateTask, Task};
use crate::keycloak::AuthUser;

pub fn create_router(pool: PgPool) -> Router {
    Router::new()
        .route("/tasks", post(create_task).get(list_tasks))
        .route("/health", get(health)) // Added for Docker health check
        .with_state(pool)
}



async fn create_task(
    State(pool): State<PgPool>,
    auth_user: AuthUser,
    Json(task): Json<CreateTask>,
) -> impl IntoResponse {
    // Use Keycloak user ID directly (no UUID conversion needed)
    let result = sqlx::query_as::<_, Task>(
        "INSERT INTO tasks (user_id, title, description, status) VALUES ($1, $2, $3, $4) RETURNING *"
    )
    .bind(&auth_user.user_id)
    .bind(&task.title)
    .bind(&task.description)
    .bind(&task.status)
    .fetch_one(&pool)
    .await;

    match result {
        Ok(task) => (StatusCode::CREATED, format!("Task created: {}", task.id)),
        Err(e) => (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()),
    }
}

async fn list_tasks(
    State(pool): State<PgPool>,
    auth_user: AuthUser,
) -> impl IntoResponse {
    // Use Keycloak user ID directly (no UUID conversion needed)
    let result = sqlx::query_as::<_, Task>("SELECT * FROM tasks WHERE user_id = $1")
        .bind(&auth_user.user_id)
        .fetch_all(&pool)
        .await;

    match result {
        Ok(tasks) => (StatusCode::OK, Json(tasks)),
        Err(_) => (StatusCode::INTERNAL_SERVER_ERROR, Json(vec![])),
    }
}

// Health check endpoint for Docker
async fn health() -> impl IntoResponse {
    (StatusCode::OK, "Healthy")
}