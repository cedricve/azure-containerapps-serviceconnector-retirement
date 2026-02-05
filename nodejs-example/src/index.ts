/**
 * DIY Service Connector - Node.js Example
 *
 * This application demonstrates how to connect to Azure services (PostgreSQL,
 * Storage, Key Vault) using Managed Identity without relying on Azure Service Connector.
 *
 * Environment Variables:
 * - DB_HOST: PostgreSQL server hostname
 * - DB_NAME: Database name
 * - DB_PORT: PostgreSQL port (default: 5432)
 * - DB_AAD_PRINCIPAL: Application (Client) ID of the Managed Identity
 * - STORAGE_ACCOUNT: Azure Storage account name
 * - KEYVAULT_NAME: Azure Key Vault name
 * - PORT: HTTP server port (default: 3000)
 * - AZURE_CLIENT_ID: (Optional) User-Assigned Managed Identity client ID
 */

import express, { Request, Response, NextFunction } from "express";
import * as postgres from "./services/postgres.js";
import * as storage from "./services/storage.js";
import * as keyvault from "./services/keyvault.js";

const app = express();
const PORT = parseInt(process.env.PORT || "3000", 10);

// Middleware
app.use(express.json());

// Request logging
app.use((req: Request, _res: Response, next: NextFunction) => {
  console.log(`${new Date().toISOString()} ${req.method} ${req.path}`);
  next();
});

// ============================================================================
// Health Endpoints
// ============================================================================

/**
 * Basic health check
 */
app.get("/health", (_req: Request, res: Response) => {
  res.json({ status: "healthy", timestamp: new Date().toISOString() });
});

/**
 * Detailed health check for all services
 */
app.get("/health/detailed", async (_req: Request, res: Response) => {
  const checks: Record<string, { healthy: boolean; error?: string }> = {};

  // Check PostgreSQL (if configured)
  if (process.env.DB_HOST && process.env.DB_AAD_PRINCIPAL) {
    try {
      const pool = await postgres.getPool();
      checks.postgresql = { healthy: await pool.healthCheck() };
    } catch (error) {
      checks.postgresql = {
        healthy: false,
        error: error instanceof Error ? error.message : String(error),
      };
    }
  } else {
    checks.postgresql = { healthy: false, error: "Not configured" };
  }

  // Check Storage (if configured)
  if (process.env.STORAGE_ACCOUNT) {
    try {
      checks.storage = { healthy: await storage.healthCheck() };
    } catch (error) {
      checks.storage = {
        healthy: false,
        error: error instanceof Error ? error.message : String(error),
      };
    }
  } else {
    checks.storage = { healthy: false, error: "Not configured" };
  }

  // Check Key Vault (if configured)
  if (process.env.KEYVAULT_NAME) {
    try {
      checks.keyvault = { healthy: await keyvault.healthCheck() };
    } catch (error) {
      checks.keyvault = {
        healthy: false,
        error: error instanceof Error ? error.message : String(error),
      };
    }
  } else {
    checks.keyvault = { healthy: false, error: "Not configured" };
  }

  const allHealthy = Object.values(checks).every((c) => c.healthy);
  res.status(allHealthy ? 200 : 503).json({
    status: allHealthy ? "healthy" : "unhealthy",
    timestamp: new Date().toISOString(),
    checks,
  });
});

// ============================================================================
// PostgreSQL Demo Endpoints
// ============================================================================

/**
 * Test PostgreSQL connection
 */
app.get("/api/postgres/test", async (_req: Request, res: Response) => {
  try {
    const result = await postgres.exampleQuery();
    res.json({
      success: true,
      data: result,
      message: "Successfully connected to PostgreSQL with Managed Identity",
    });
  } catch (error) {
    console.error("PostgreSQL test failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
      hint: "Ensure DB_HOST, DB_NAME, DB_PORT, and DB_AAD_PRINCIPAL are configured, and the database role exists",
    });
  }
});

/**
 * Execute a custom query (for demo purposes - don't expose in production!)
 */
app.post("/api/postgres/query", async (req: Request, res: Response) => {
  try {
    const { query, params } = req.body as { query: string; params?: unknown[] };

    if (!query) {
      res.status(400).json({ error: "Query is required" });
      return;
    }

    const pool = await postgres.getPool();
    const result = await pool.query(query, params);

    res.json({
      success: true,
      rowCount: result.rowCount,
      rows: result.rows,
    });
  } catch (error) {
    console.error("PostgreSQL query failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
    });
  }
});

// ============================================================================
// Storage Demo Endpoints
// ============================================================================

/**
 * List blobs in a container
 */
app.get("/api/storage/:container", async (req: Request, res: Response) => {
  try {
    const { container } = req.params;
    const prefix = req.query.prefix as string | undefined;

    const blobs = await storage.listBlobs(container, prefix);

    res.json({
      success: true,
      container,
      blobs,
      count: blobs.length,
    });
  } catch (error) {
    console.error("Storage list failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
      hint: "Ensure STORAGE_ACCOUNT is configured and the identity has Storage Blob Data Contributor role",
    });
  }
});

/**
 * Upload a blob
 */
app.post("/api/storage/:container/:blobName", async (req: Request, res: Response) => {
  try {
    const { container, blobName } = req.params;
    const contentType = req.headers["content-type"] || "application/octet-stream";

    // For demo, we'll use the raw body as content
    const content = JSON.stringify(req.body);

    const result = await storage.uploadBlob(container, blobName, content, contentType);

    res.json({
      success: true,
      url: result.url,
      etag: result.etag,
    });
  } catch (error) {
    console.error("Storage upload failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
    });
  }
});

/**
 * Download a blob
 */
app.get("/api/storage/:container/:blobName", async (req: Request, res: Response) => {
  try {
    const { container, blobName } = req.params;

    const content = await storage.downloadBlobAsString(container, blobName);

    res.json({
      success: true,
      content,
    });
  } catch (error) {
    console.error("Storage download failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
    });
  }
});

// ============================================================================
// Key Vault Demo Endpoints
// ============================================================================

/**
 * List secrets (names only)
 */
app.get("/api/keyvault", async (_req: Request, res: Response) => {
  try {
    const secrets = await keyvault.listSecrets();

    res.json({
      success: true,
      secrets,
      count: secrets.length,
    });
  } catch (error) {
    console.error("Key Vault list failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
      hint: "Ensure KEYVAULT_NAME is configured and the identity has Key Vault Secrets User role (RBAC)",
    });
  }
});

/**
 * Get a secret value
 */
app.get("/api/keyvault/:secretName", async (req: Request, res: Response) => {
  try {
    const { secretName } = req.params;

    const secret = await keyvault.getSecretWithMetadata(secretName);

    res.json({
      success: true,
      name: secretName,
      // Note: In production, you might not want to return the actual value via API
      value: secret.value ? "[REDACTED]" : undefined,
      metadata: {
        contentType: secret.contentType,
        createdOn: secret.createdOn,
        updatedOn: secret.updatedOn,
        expiresOn: secret.expiresOn,
        enabled: secret.enabled,
      },
    });
  } catch (error) {
    console.error("Key Vault get failed:", error);
    res.status(500).json({
      success: false,
      error: error instanceof Error ? error.message : String(error),
    });
  }
});

// ============================================================================
// Info Endpoint
// ============================================================================

/**
 * Show configuration info (non-sensitive)
 */
app.get("/api/info", (_req: Request, res: Response) => {
  res.json({
    app: "diy-service-connector-nodejs",
    version: "1.0.0",
    configuration: {
      postgresql: {
        host: process.env.DB_HOST || "Not configured",
        database: process.env.DB_NAME || "Not configured",
        port: process.env.DB_PORT || "5432",
        aadPrincipal: process.env.DB_AAD_PRINCIPAL
          ? `${process.env.DB_AAD_PRINCIPAL.substring(0, 8)}...`
          : "Not configured",
      },
      storage: {
        account: process.env.STORAGE_ACCOUNT || "Not configured",
      },
      keyVault: {
        name: process.env.KEYVAULT_NAME || "Not configured",
      },
      identity: {
        clientId: process.env.AZURE_CLIENT_ID
          ? `${process.env.AZURE_CLIENT_ID.substring(0, 8)}...`
          : "Using DefaultAzureCredential",
      },
    },
    documentation: {
      postgresql:
        "For PostgreSQL, the app uses token-as-password authentication. " +
        "The DB_AAD_PRINCIPAL must be the Application (Client) ID of the Managed Identity, " +
        "matching the PostgreSQL role created with CREATE ROLE '<clientId>' WITH LOGIN IN ROLE azure_ad_user;",
      storage:
        "For Storage, the app uses RBAC with DefaultAzureCredential. " +
        "The identity needs Storage Blob Data Contributor (or Reader) role.",
      keyVault:
        "For Key Vault, the app uses RBAC with DefaultAzureCredential. " +
        "The identity needs Key Vault Secrets User role. Note that newer vaults default to RBAC mode.",
    },
  });
});

// ============================================================================
// Error Handler
// ============================================================================

app.use((err: Error, _req: Request, res: Response, _next: NextFunction) => {
  console.error("Unhandled error:", err);
  res.status(500).json({
    error: "Internal server error",
    message: err.message,
  });
});

// ============================================================================
// Server Startup
// ============================================================================

async function startServer(): Promise<void> {
  try {
    // Initialize PostgreSQL pool if configured
    if (process.env.DB_HOST && process.env.DB_AAD_PRINCIPAL) {
      console.log("Initializing PostgreSQL connection pool...");
      await postgres.getPool();
    } else {
      console.log("PostgreSQL not configured (DB_HOST or DB_AAD_PRINCIPAL missing)");
    }

    // Start the HTTP server
    app.listen(PORT, () => {
      console.log(`Server running on port ${PORT}`);
      console.log(`Health check: http://localhost:${PORT}/health`);
      console.log(`API info: http://localhost:${PORT}/api/info`);
    });
  } catch (error) {
    console.error("Failed to start server:", error);
    process.exit(1);
  }
}

// Handle graceful shutdown
process.on("SIGINT", async () => {
  console.log("\nShutting down...");
  await postgres.closePool();
  process.exit(0);
});

process.on("SIGTERM", async () => {
  console.log("\nShutting down...");
  await postgres.closePool();
  process.exit(0);
});

// Start the server
startServer();
