# Stage 1: Build
FROM rust:latest AS builder
WORKDIR /app
# Copy only necessary files
COPY Cargo.toml Cargo.lock ./
COPY src/ ./src/
COPY migrations/ ./migrations/
# Build the application in release mode
RUN cargo build --release
# Optimize the binary
RUN strip target/release/task-api

# Stage 2: Runtime
FROM debian:bookworm-slim
WORKDIR /app

# Install runtime dependencies
RUN apt-get update && apt-get install -y \
    libpq-dev \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Copy the binary from the builder stage
COPY --from=builder /app/target/release/task-api /usr/local/bin/task-api

# Create a non-root user and switch to it
RUN useradd -m -r -u 1000 appuser
USER appuser

# Expose port
EXPOSE 3000

# Health check
HEALTHCHECK --interval=30s --timeout=3s \
    CMD curl -f http://localhost:3000/health || exit 1

# Run the application
CMD ["task-api"]