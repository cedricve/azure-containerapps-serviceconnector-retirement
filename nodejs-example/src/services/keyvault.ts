/**
 * Azure Key Vault Service with Managed Identity Authentication
 *
 * This module demonstrates how to connect to Azure Key Vault using
 * DefaultAzureCredential and RBAC.
 *
 * Required RBAC role: Key Vault Secrets User (for reading secrets)
 *
 * IMPORTANT: Newer Key Vault instances default to RBAC mode. If you encounter
 * 403 errors, ensure your Managed Identity has the appropriate RBAC role, not
 * just access policies.
 */

import { SecretClient, KeyVaultSecret } from "@azure/keyvault-secrets";
import { getCredential } from "../utils/credential.js";

// Configuration from environment variables
const config = {
  vaultName: process.env.KEYVAULT_NAME,
};

// Cache the SecretClient instance
let secretClientInstance: SecretClient | null = null;

/**
 * Get or create the SecretClient with Managed Identity authentication.
 */
export function getSecretClient(): SecretClient {
  if (secretClientInstance) {
    return secretClientInstance;
  }

  if (!config.vaultName) {
    throw new Error(
      "KEYVAULT_NAME environment variable is required. " +
        "This should be your Key Vault name (not the full URL)."
    );
  }

  const credential = getCredential();
  const vaultUrl = `https://${config.vaultName}.vault.azure.net`;

  secretClientInstance = new SecretClient(vaultUrl, credential);
  console.log(`Azure Key Vault client initialized for vault: ${config.vaultName}`);

  return secretClientInstance;
}

/**
 * Get a secret from Key Vault.
 *
 * @param secretName - The name of the secret
 * @param version - Optional specific version (defaults to latest)
 */
export async function getSecret(secretName: string, version?: string): Promise<string | undefined> {
  const client = getSecretClient();
  const secret = await client.getSecret(secretName, { version });
  return secret.value;
}

/**
 * Get a secret with full metadata.
 */
export async function getSecretWithMetadata(
  secretName: string,
  version?: string
): Promise<{
  value: string | undefined;
  id: string | undefined;
  contentType: string | undefined;
  createdOn: Date | undefined;
  updatedOn: Date | undefined;
  expiresOn: Date | undefined;
  enabled: boolean | undefined;
  tags: Record<string, string> | undefined;
}> {
  const client = getSecretClient();
  const secret = await client.getSecret(secretName, { version });

  return {
    value: secret.value,
    id: secret.properties.id,
    contentType: secret.properties.contentType,
    createdOn: secret.properties.createdOn,
    updatedOn: secret.properties.updatedOn,
    expiresOn: secret.properties.expiresOn,
    enabled: secret.properties.enabled,
    tags: secret.properties.tags,
  };
}

/**
 * Set a secret in Key Vault.
 *
 * @param secretName - The name of the secret
 * @param value - The secret value
 * @param options - Optional settings like contentType, tags, expiresOn
 */
export async function setSecret(
  secretName: string,
  value: string,
  options?: {
    contentType?: string;
    tags?: Record<string, string>;
    expiresOn?: Date;
  }
): Promise<KeyVaultSecret> {
  const client = getSecretClient();

  const secret = await client.setSecret(secretName, value, {
    contentType: options?.contentType,
    tags: options?.tags,
    expiresOn: options?.expiresOn,
  });

  console.log(`Secret set: ${secretName}`);
  return secret;
}

/**
 * Delete a secret from Key Vault.
 * Note: This initiates a soft-delete. The secret can be recovered during the retention period.
 */
export async function deleteSecret(secretName: string): Promise<void> {
  const client = getSecretClient();
  const poller = await client.beginDeleteSecret(secretName);
  await poller.pollUntilDone();
  console.log(`Secret deleted: ${secretName}`);
}

/**
 * List all secrets in the vault (names only, not values).
 */
export async function listSecrets(): Promise<string[]> {
  const client = getSecretClient();
  const secrets: string[] = [];

  for await (const secretProperties of client.listPropertiesOfSecrets()) {
    if (secretProperties.name) {
      secrets.push(secretProperties.name);
    }
  }

  return secrets;
}

/**
 * Check if a secret exists.
 */
export async function secretExists(secretName: string): Promise<boolean> {
  try {
    const client = getSecretClient();
    await client.getSecret(secretName);
    return true;
  } catch (error: unknown) {
    if (error instanceof Error && error.name === "RestError") {
      const restError = error as { statusCode?: number };
      if (restError.statusCode === 404) {
        return false;
      }
    }
    throw error;
  }
}

/**
 * Health check - verify the connection is working.
 */
export async function healthCheck(): Promise<boolean> {
  try {
    const client = getSecretClient();
    // List secrets (just the first one) to verify connectivity
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    for await (const _ of client.listPropertiesOfSecrets()) {
      break;
    }
    return true;
  } catch {
    return false;
  }
}

/**
 * Utility: Load multiple secrets at once.
 *
 * @param secretNames - Array of secret names to load
 * @returns Map of secret names to values
 */
export async function loadSecrets(
  secretNames: string[]
): Promise<Map<string, string | undefined>> {
  const results = new Map<string, string | undefined>();

  await Promise.all(
    secretNames.map(async (name) => {
      try {
        const value = await getSecret(name);
        results.set(name, value);
      } catch (error) {
        console.warn(`Failed to load secret: ${name}`, error);
        results.set(name, undefined);
      }
    })
  );

  return results;
}
