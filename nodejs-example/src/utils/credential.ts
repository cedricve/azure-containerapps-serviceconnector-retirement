/**
 * Credential Utility
 *
 * Provides a centralized credential instance for Azure SDK clients.
 * Uses DefaultAzureCredential which automatically handles:
 * - Managed Identity (when running in Azure)
 * - Azure CLI credentials (for local development)
 * - Environment variables (for CI/CD)
 */

import { DefaultAzureCredential, ManagedIdentityCredential } from "@azure/identity";

// Cache the credential instance
let credentialInstance: DefaultAzureCredential | ManagedIdentityCredential | null = null;

/**
 * Get the Azure credential instance.
 * Uses Managed Identity when a client ID is provided, otherwise DefaultAzureCredential.
 */
export function getCredential(): DefaultAzureCredential | ManagedIdentityCredential {
  if (credentialInstance) {
    return credentialInstance;
  }

  const managedIdentityClientId = process.env.AZURE_CLIENT_ID;

  if (managedIdentityClientId) {
    // In production with User-Assigned Managed Identity
    console.log(`Using ManagedIdentityCredential with client ID: ${managedIdentityClientId}`);
    credentialInstance = new ManagedIdentityCredential(managedIdentityClientId);
  } else {
    // Local development or System-Assigned MI
    console.log("Using DefaultAzureCredential");
    credentialInstance = new DefaultAzureCredential();
  }

  return credentialInstance;
}

/**
 * Token cache for services that require token-as-password pattern (e.g., PostgreSQL)
 */
interface CachedToken {
  token: string;
  expiresOn: Date;
}

const tokenCache = new Map<string, CachedToken>();

/**
 * Get an access token for the specified scope with caching.
 * Automatically refreshes tokens 5 minutes before expiry.
 *
 * @param scope - The Azure resource scope (e.g., "https://ossrdbms-aad.database.windows.net/.default")
 * @returns The access token string
 */
export async function getAccessToken(scope: string): Promise<string> {
  const cached = tokenCache.get(scope);
  const now = new Date();
  const bufferMs = 5 * 60 * 1000; // 5 minutes buffer

  // Return cached token if still valid (with buffer)
  if (cached && cached.expiresOn.getTime() - now.getTime() > bufferMs) {
    return cached.token;
  }

  // Acquire new token
  const credential = getCredential();
  const tokenResponse = await credential.getToken(scope);

  if (!tokenResponse || !tokenResponse.token) {
    throw new Error(`Failed to acquire token for scope: ${scope}`);
  }

  // Cache the new token
  tokenCache.set(scope, {
    token: tokenResponse.token,
    expiresOn: new Date(tokenResponse.expiresOnTimestamp),
  });

  console.log(`Acquired new token for scope: ${scope}, expires: ${new Date(tokenResponse.expiresOnTimestamp).toISOString()}`);

  return tokenResponse.token;
}

/**
 * Clear all cached tokens (useful for testing or credential rotation)
 */
export function clearTokenCache(): void {
  tokenCache.clear();
}

/**
 * Azure resource scopes for common services
 */
export const AzureScopes = {
  /** PostgreSQL Flexible Server (Entra ID auth) */
  POSTGRESQL: "https://ossrdbms-aad.database.windows.net/.default",

  /** Azure Storage */
  STORAGE: "https://storage.azure.com/.default",

  /** Azure Key Vault */
  KEYVAULT: "https://vault.azure.net/.default",

  /** Azure Service Bus */
  SERVICEBUS: "https://servicebus.azure.net/.default",

  /** Azure Event Hubs */
  EVENTHUBS: "https://eventhubs.azure.net/.default",

  /** Azure Cosmos DB */
  COSMOSDB: "https://cosmos.azure.com/.default",

  /** Azure Resource Management */
  ARM: "https://management.azure.com/.default",
} as const;
