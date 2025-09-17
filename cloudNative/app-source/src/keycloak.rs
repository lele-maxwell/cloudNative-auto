use axum::{
    extract::FromRequestParts,
    http::{self, StatusCode},
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

/// Keycloak configuration
#[derive(Debug, Clone)]
pub struct KeycloakConfig {
    pub url: String,
    pub realm: String,
    pub client_id: String,
}

impl KeycloakConfig {
    pub fn from_env() -> Self {
        Self {
            url: std::env::var("KEYCLOAK_URL")
                .expect("KEYCLOAK_URL must be set in the environment"),
            realm: std::env::var("KEYCLOAK_REALM")
                .expect("KEYCLOAK_REALM must be set in the environment"),
            client_id: std::env::var("KEYCLOAK_CLIENT_ID")
                .expect("KEYCLOAK_CLIENT_ID must be set in the environment"),
        }
    }

    /// Get the token introspection URL
    pub fn token_introspection_url(&self) -> String {
        format!("{}/realms/{}/protocol/openid-connect/token/introspect", 
                self.url, self.realm)
    }
}

/// Keycloak JWT token claims
#[derive(Debug, Serialize, Deserialize)]
pub struct KeycloakClaims {
    pub sub: String,           // User ID
    pub preferred_username: Option<String>,
    pub email: Option<String>,
    pub given_name: Option<String>,
    pub family_name: Option<String>,
    pub realm_access: Option<RealmAccess>,
    pub resource_access: Option<HashMap<String, ResourceAccess>>,
    pub exp: usize,            // Expiration time
    pub iat: Option<usize>,    // Issued at
    pub iss: Option<String>,   // Issuer
    pub aud: Option<Vec<String>>, // Audience
}

#[derive(Debug, Serialize, Deserialize)]
pub struct RealmAccess {
    pub roles: Vec<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct ResourceAccess {
    pub roles: Vec<String>,
}

/// Custom extractor for authenticated users from Keycloak tokens
#[derive(Debug)]
pub struct AuthUser {
    pub user_id: String,
    pub username: Option<String>,
    pub email: Option<String>,
    pub roles: Vec<String>,
}

/// Keycloak client for token validation
pub struct KeycloakClient {
    config: KeycloakConfig,
    client: reqwest::Client,
}

impl KeycloakClient {
    pub fn new(config: KeycloakConfig) -> Self {
        Self {
            config,
            client: reqwest::Client::new(),
        }
    }

    /// Validate token using Keycloak's token introspection endpoint
    pub async fn validate_token(&self, token: &str) -> Result<KeycloakClaims, String> {
        // Get client secret - REQUIRED for Keycloak integration
        let client_secret = std::env::var("KEYCLOAK_CLIENT_SECRET")
            .map_err(|_| "KEYCLOAK_CLIENT_SECRET must be set for Keycloak integration")?;
        
        // Validate token with Keycloak introspection
        self.validate_token_with_introspection(token, &client_secret).await
    }

    /// Validate token using introspection endpoint (requires client secret)
    async fn validate_token_with_introspection(&self, token: &str, client_secret: &str) -> Result<KeycloakClaims, String> {
        let introspection_url = self.config.token_introspection_url();
        
        let mut params = std::collections::HashMap::new();
        params.insert("token", token);
        params.insert("client_id", &self.config.client_id);
        params.insert("client_secret", client_secret);

        let response = self.client
            .post(&introspection_url)
            .form(&params)
            .send()
            .await
            .map_err(|e| format!("Failed to introspect token: {}", e))?;

        if !response.status().is_success() {
            return Err(format!("Token introspection failed with status: {}", response.status()));
        }

        let introspection_result: serde_json::Value = response
            .json()
            .await
            .map_err(|e| format!("Failed to parse introspection response: {}", e))?;

        if !introspection_result.get("active").and_then(|v| v.as_bool()).unwrap_or(false) {
            return Err("Token is not active".to_string());
        }

        // Extract claims from the introspection response
        let sub = introspection_result
            .get("sub")
            .and_then(|v| v.as_str())
            .ok_or("Missing 'sub' claim")?
            .to_string();

        let preferred_username = introspection_result
            .get("preferred_username")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());

        let email = introspection_result
            .get("email")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());

        let given_name = introspection_result
            .get("given_name")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());

        let family_name = introspection_result
            .get("family_name")
            .and_then(|v| v.as_str())
            .map(|s| s.to_string());

        // Extract roles from realm_access
        let mut roles = Vec::new();
        if let Some(realm_access) = introspection_result.get("realm_access") {
            if let Some(roles_array) = realm_access.get("roles").and_then(|v| v.as_array()) {
                for role in roles_array {
                    if let Some(role_str) = role.as_str() {
                        roles.push(role_str.to_string());
                    }
                }
            }
        }

        // Extract exp claim
        let exp = introspection_result
            .get("exp")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as usize;

        Ok(KeycloakClaims {
            sub,
            preferred_username,
            email,
            given_name,
            family_name,
            realm_access: Some(RealmAccess { roles: roles.clone() }),
            resource_access: None,
            exp,
            iat: None,
            iss: None,
            aud: None,
        })
    }
}

/// Implement FromRequestParts for AuthUser to extract user info from Keycloak tokens
#[axum::async_trait]
impl<S> FromRequestParts<S> for AuthUser
where
    S: Send + Sync,
{
    type Rejection = (StatusCode, String);

    async fn from_request_parts(parts: &mut axum::http::request::Parts, _state: &S) -> Result<Self, Self::Rejection> {
        // Extract Authorization header
        let auth_header = parts.headers.get(http::header::AUTHORIZATION)
            .and_then(|h| h.to_str().ok());
        
        if let Some(auth_value) = auth_header {
            if auth_value.starts_with("Bearer ") {
                let token = auth_value.replace("Bearer ", "");
                
                // Initialize Keycloak client
                let config = KeycloakConfig::from_env();
                let client = KeycloakClient::new(config);
                
                // Validate token with Keycloak
                match client.validate_token(&token).await {
                    Ok(claims) => {
                        return Ok(AuthUser {
                            user_id: claims.sub,
                            username: claims.preferred_username,
                            email: claims.email,
                            roles: claims.realm_access
                                .map(|ra| ra.roles)
                                .unwrap_or_default(),
                        });
                    }
                    Err(e) => {
                        return Err((StatusCode::UNAUTHORIZED, format!("Token validation failed: {}", e)));
                    }
                }
            }
        }
        
        Err((StatusCode::UNAUTHORIZED, "Missing or invalid Authorization header".to_string()))
    }
}