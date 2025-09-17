# Task API - Rust Web Application

A RESTful API built with Rust using Axum framework, SQLx for database operations, PostgreSQL for data persistence, and Keycloak for authentication.

## Features

- **Keycloak Integration**: Secure authentication using Keycloak identity provider
- **Task Management**: CRUD operations for tasks
- **Token Validation**: Real-time token validation with Keycloak
- **Database Migrations**: Automated database schema management
- **Docker Support**: Containerized deployment

## Technology Stack

- **Framework**: Axum 0.6.20
- **Database**: PostgreSQL with SQLx 0.6.3
- **Authentication**: Keycloak integration with token introspection
- **HTTP Client**: Reqwest for Keycloak API calls
- **Serialization**: Serde for JSON handling
- **Logging**: Tracing for structured logging

## API Endpoints

### Task Management
- `POST /tasks` - Create a new task (requires Keycloak authentication)
- `GET /tasks` - List all tasks for authenticated user (requires Keycloak authentication)

### System
- `GET /health` - Health check endpoint (no authentication required)

**Note**: User management is now handled by Keycloak. Users must authenticate through Keycloak to obtain access tokens.

## Project Structure

```
task-api/
├── src/
│   ├── main.rs          # Application entry point and server setup
│   ├── models.rs        # Data models and structures
│   ├── routes.rs        # API route handlers
│   └── keycloak.rs      # Keycloak integration and authentication
├── migrations/
│   └── 0001_create_tables.sql  # Database schema
├── config.env           # Environment configuration (created by setup)
├── setup_env.sh         # Environment setup script
├── setup_database.sh    # Database setup script
├── test_keycloak_api.sh # Keycloak API testing script
├── KEYCLOAK_CONFIG.md   # Keycloak configuration guide
├── SETUP_GUIDE.md       # Detailed setup instructions
├── Dockerfile           # Container build configuration
└── README.md           # This file
```

## Database Schema

### Tasks Table
- `id`: UUID (Primary Key)
- `user_id`: UUID (Keycloak user ID)
- `title`: VARCHAR(100)
- `description`: TEXT (Optional)
- `status`: VARCHAR(20)
- `created_at`: TIMESTAMP WITH TIME ZONE

**Note**: The users table is no longer used as user management is handled by Keycloak. The `user_id` field in tasks now stores the Keycloak user ID.

## Setup and Running

### Prerequisites
- Rust 1.80.0 or later
- PostgreSQL 16
- Keycloak server running and configured
- Docker (optional)

### Local Development

1. **Start PostgreSQL**:
   ```bash
   docker run -d --name task-db \
     -e POSTGRES_USER=user \
     -e POSTGRES_PASSWORD=pass \
     -e POSTGRES_DB=task_db \
     -p 5432:5432 postgres:16
   ```

2. **Set environment variables**:
   ```bash
   export DATABASE_URL="postgres://user:pass@localhost:5432/task_db"
   export KEYCLOAK_URL="http://keycloak.local"
   export KEYCLOAK_REALM="myrealm"
   export KEYCLOAK_CLIENT_ID="myclient"
   ```

3. **Run the application**:
   ```bash
   cargo run
   ```

4. **Test the API**:
   ```bash
   ./test_keycloak_api.sh
   ```

### Docker Deployment

1. **Build the image**:
   ```bash
   docker build -t task-api:latest .
   ```

2. **Run with Docker Compose** (recommended):
   ```yaml
   version: '3.8'
   services:
     postgres:
       image: postgres:16
       environment:
         POSTGRES_USER: user
         POSTGRES_PASSWORD: pass
         POSTGRES_DB: task_db
       ports:
         - "5432:5432"
     
     api:
       image: task-api:latest
       environment:
         DATABASE_URL: postgres://user:pass@postgres:5432/task_db
         KEYCLOAK_URL: http://keycloak.local
         KEYCLOAK_REALM: myrealm
         KEYCLOAK_CLIENT_ID: myclient
       ports:
         - "3000:3000"
       depends_on:
         - postgres
   ```

## Environment Variables

- `DATABASE_URL`: PostgreSQL connection string (default: `postgres://user:pass@localhost:5432/task_db`)
- `KEYCLOAK_URL`: Keycloak server URL (default: `http://keycloak.local`)
- `KEYCLOAK_REALM`: Keycloak realm name (default: `myrealm`)
- `KEYCLOAK_CLIENT_ID`: Keycloak client ID (default: `myclient`)

## API Usage Examples

### Get Access Token from Keycloak
```bash
curl -X POST http://keycloak.local/realms/myrealm/protocol/openid-connect/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=password" \
  -d "client_id=myclient" \
  -d "username=your-username" \
  -d "password=your-password"
```

### Create Task
```bash
curl -X POST http://localhost:3000/tasks \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <your-keycloak-token>" \
  -d '{"title": "Test Task", "description": "Do something", "status": "pending"}'
```

### List Tasks
```bash
curl -X GET http://localhost:3000/tasks \
  -H "Authorization: Bearer <your-keycloak-token>"
```

### Health Check
```bash
curl -X GET http://localhost:3000/health
```

## Development Status

✅ **Completed Features:**
- Project structure and dependencies
- Database models and migrations
- Keycloak integration for authentication
- Token validation with Keycloak introspection
- Task CRUD operations
- API route handlers
- Docker configuration
- Comprehensive documentation and testing scripts

⚠️ **Known Issues:**
- Database connection authentication needs refinement for external connections
- Error handling could be more comprehensive
- User ID format validation (Keycloak IDs may not always be UUIDs)

🔄 **Next Steps:**
- Resolve PostgreSQL authentication for external connections
- Add comprehensive error handling
- Add input validation
- Add unit and integration tests
- Deploy to K3s cluster
- Consider user ID mapping table for non-UUID Keycloak user IDs

## Deployment to K3s

The application is ready for deployment to the K3s cluster. The Docker image can be built and pushed to the local registry:

```bash
docker build -t task-api:latest .
docker tag task-api:latest registry.local:5000/task-api:latest
docker push registry.local:5000/task-api:latest
```

Then deploy using Kubernetes manifests with appropriate ConfigMaps and Services for PostgreSQL integration.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests
5. Submit a pull request

## License

This project is licensed under the MIT License.