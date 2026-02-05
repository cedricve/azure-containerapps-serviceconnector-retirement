/**
 * PostgreSQL Service with Managed Identity Authentication
 *
 * This module demonstrates the "token-as-password" pattern for connecting to
 * Azure Database for PostgreSQL Flexible Server using Entra ID (Azure AD) authentication.
 *
 * Key concepts:
 * 1. The database role must be named using the Application (Client) ID of the Managed Identity
 * 2. The token is used as the password
 * 3. Tokens expire (~1 hour) and must be refreshed
 */

import { Client, Pool, PoolConfig, QueryResult, QueryResultRow } from "pg";
import { getAccessToken, AzureScopes } from "../utils/credential.js";

// Configuration from environment variables
const config = {
  host: process.env.DB_HOST || "localhost",
  database: process.env.DB_NAME || "postgres",
  port: parseInt(process.env.DB_PORT || "5432", 10),
  // CRITICAL: This must be the Application (Client) ID of the Managed Identity
  // It must match the PostgreSQL role created with: CREATE ROLE "<clientId>" WITH LOGIN IN ROLE azure_ad_user;
  user: process.env.DB_AAD_PRINCIPAL,
  ssl: {
    rejectUnauthorized: process.env.DB_SSL_REJECT_UNAUTHORIZED !== "false",
  },
};

/**
 * Create a single PostgreSQL client with Managed Identity authentication.
 * Best for one-off queries or transactions.
 */
export async function createClient(): Promise<Client> {
  if (!config.user) {
    throw new Error(
      "DB_AAD_PRINCIPAL environment variable is required. " +
        "This should be the Application (Client) ID of your Managed Identity."
    );
  }

  // Acquire token for PostgreSQL
  const token = await getAccessToken(AzureScopes.POSTGRESQL);

  const client = new Client({
    host: config.host,
    database: config.database,
    port: config.port,
    user: config.user,
    password: token, // Token as password
    ssl: config.ssl,
  });

  await client.connect();
  return client;
}

/**
 * Token-refreshing connection pool for PostgreSQL.
 *
 * This class wraps pg.Pool and handles token refresh automatically.
 * Tokens typically expire after ~1 hour, so we refresh before expiry.
 */
export class TokenRefreshingPool {
  private pool: Pool | null = null;
  private tokenRefreshInterval: NodeJS.Timeout | null = null;
  private readonly refreshIntervalMs = 45 * 60 * 1000; // 45 minutes

  constructor(private poolConfig?: Partial<PoolConfig>) {}

  /**
   * Initialize the connection pool with a fresh token.
   */
  async initialize(): Promise<void> {
    await this.createPool();
    this.startTokenRefresh();
    console.log("PostgreSQL pool initialized with Managed Identity authentication");
  }

  /**
   * Create a new pool with a fresh token.
   */
  private async createPool(): Promise<void> {
    if (!config.user) {
      throw new Error(
        "DB_AAD_PRINCIPAL environment variable is required. " +
          "This should be the Application (Client) ID of your Managed Identity."
      );
    }

    const token = await getAccessToken(AzureScopes.POSTGRESQL);

    // Close existing pool if any
    if (this.pool) {
      await this.pool.end();
    }

    this.pool = new Pool({
      host: config.host,
      database: config.database,
      port: config.port,
      user: config.user,
      password: token,
      ssl: config.ssl,
      // Pool settings
      max: this.poolConfig?.max ?? 10,
      min: this.poolConfig?.min ?? 2,
      idleTimeoutMillis: this.poolConfig?.idleTimeoutMillis ?? 30000,
      connectionTimeoutMillis: this.poolConfig?.connectionTimeoutMillis ?? 5000,
      ...this.poolConfig,
    });

    // Handle pool errors
    this.pool.on("error", (err) => {
      console.error("Unexpected PostgreSQL pool error:", err);
    });
  }

  /**
   * Start automatic token refresh.
   */
  private startTokenRefresh(): void {
    if (this.tokenRefreshInterval) {
      clearInterval(this.tokenRefreshInterval);
    }

    this.tokenRefreshInterval = setInterval(async () => {
      try {
        console.log("Refreshing PostgreSQL pool with new token...");
        await this.createPool();
        console.log("PostgreSQL pool token refreshed successfully");
      } catch (error) {
        console.error("Failed to refresh PostgreSQL pool token:", error);
      }
    }, this.refreshIntervalMs);
  }

  /**
   * Execute a query on the pool.
   */
  async query<T extends QueryResultRow = QueryResultRow>(
    text: string,
    values?: unknown[]
  ): Promise<QueryResult<T>> {
    if (!this.pool) {
      throw new Error("Pool not initialized. Call initialize() first.");
    }
    return this.pool.query<T>(text, values);
  }

  /**
   * Get a client from the pool for transactions.
   */
  async getClient(): Promise<ReturnType<Pool["connect"]>> {
    if (!this.pool) {
      throw new Error("Pool not initialized. Call initialize() first.");
    }
    return this.pool.connect();
  }

  /**
   * Close the pool and stop token refresh.
   */
  async close(): Promise<void> {
    if (this.tokenRefreshInterval) {
      clearInterval(this.tokenRefreshInterval);
      this.tokenRefreshInterval = null;
    }
    if (this.pool) {
      await this.pool.end();
      this.pool = null;
    }
    console.log("PostgreSQL pool closed");
  }

  /**
   * Health check - verify the connection is working.
   */
  async healthCheck(): Promise<boolean> {
    try {
      const result = await this.query("SELECT 1 as health");
      return result.rows[0]?.health === 1;
    } catch {
      return false;
    }
  }
}

// Singleton pool instance
let poolInstance: TokenRefreshingPool | null = null;

/**
 * Get or create the singleton pool instance.
 */
export async function getPool(): Promise<TokenRefreshingPool> {
  if (!poolInstance) {
    poolInstance = new TokenRefreshingPool({
      max: 10,
      min: 2,
    });
    await poolInstance.initialize();
  }
  return poolInstance;
}

/**
 * Close the singleton pool instance.
 */
export async function closePool(): Promise<void> {
  if (poolInstance) {
    await poolInstance.close();
    poolInstance = null;
  }
}

/**
 * Example usage demonstrating a simple query.
 */
export async function exampleQuery(): Promise<{ currentTime: Date }> {
  const pool = await getPool();
  const result = await pool.query<{ now: Date }>("SELECT NOW() as now");
  return { currentTime: result.rows[0].now };
}
