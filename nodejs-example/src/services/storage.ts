/**
 * Azure Storage Service with Managed Identity Authentication
 *
 * This module demonstrates how to connect to Azure Blob Storage using
 * DefaultAzureCredential and RBAC (no connection strings or secrets needed).
 *
 * Required RBAC role: Storage Blob Data Contributor (or Reader for read-only)
 */

import {
  BlobServiceClient,
  ContainerClient,
  BlockBlobClient,
  BlobDownloadResponseParsed,
} from "@azure/storage-blob";
import { getCredential } from "../utils/credential.js";

// Configuration from environment variables
const config = {
  accountName: process.env.STORAGE_ACCOUNT,
  // Optional: specific container name
  defaultContainer: process.env.STORAGE_CONTAINER || "default",
};

// Cache the BlobServiceClient instance
let blobServiceClientInstance: BlobServiceClient | null = null;

/**
 * Get or create the BlobServiceClient with Managed Identity authentication.
 */
export function getBlobServiceClient(): BlobServiceClient {
  if (blobServiceClientInstance) {
    return blobServiceClientInstance;
  }

  if (!config.accountName) {
    throw new Error(
      "STORAGE_ACCOUNT environment variable is required. " +
        "This should be your Azure Storage account name (not the full URL)."
    );
  }

  const credential = getCredential();
  const blobServiceUrl = `https://${config.accountName}.blob.core.windows.net`;

  blobServiceClientInstance = new BlobServiceClient(blobServiceUrl, credential);
  console.log(`Azure Blob Storage client initialized for account: ${config.accountName}`);

  return blobServiceClientInstance;
}

/**
 * Get a ContainerClient for the specified container.
 */
export function getContainerClient(containerName?: string): ContainerClient {
  const client = getBlobServiceClient();
  return client.getContainerClient(containerName || config.defaultContainer);
}

/**
 * Upload a blob to the specified container.
 */
export async function uploadBlob(
  containerName: string,
  blobName: string,
  data: string | Buffer,
  contentType?: string
): Promise<{ url: string; etag: string | undefined }> {
  const containerClient = getContainerClient(containerName);

  // Ensure container exists
  await containerClient.createIfNotExists();

  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  const uploadResponse = await blockBlobClient.upload(
    typeof data === "string" ? data : data,
    typeof data === "string" ? Buffer.byteLength(data) : data.length,
    {
      blobHTTPHeaders: contentType ? { blobContentType: contentType } : undefined,
    }
  );

  console.log(`Blob uploaded: ${blobName} to container: ${containerName}`);

  return {
    url: blockBlobClient.url,
    etag: uploadResponse.etag,
  };
}

/**
 * Download a blob as a string.
 */
export async function downloadBlobAsString(
  containerName: string,
  blobName: string
): Promise<string> {
  const containerClient = getContainerClient(containerName);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  const downloadResponse: BlobDownloadResponseParsed = await blockBlobClient.download(0);

  if (!downloadResponse.readableStreamBody) {
    throw new Error(`No content found in blob: ${blobName}`);
  }

  const chunks: Buffer[] = [];
  for await (const chunk of downloadResponse.readableStreamBody) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }

  return Buffer.concat(chunks).toString("utf-8");
}

/**
 * Download a blob as a Buffer.
 */
export async function downloadBlobAsBuffer(
  containerName: string,
  blobName: string
): Promise<Buffer> {
  const containerClient = getContainerClient(containerName);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  return blockBlobClient.downloadToBuffer();
}

/**
 * List blobs in a container.
 */
export async function listBlobs(
  containerName: string,
  prefix?: string
): Promise<string[]> {
  const containerClient = getContainerClient(containerName);
  const blobs: string[] = [];

  for await (const blob of containerClient.listBlobsFlat({ prefix })) {
    blobs.push(blob.name);
  }

  return blobs;
}

/**
 * Delete a blob.
 */
export async function deleteBlob(
  containerName: string,
  blobName: string
): Promise<void> {
  const containerClient = getContainerClient(containerName);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  await blockBlobClient.deleteIfExists();
  console.log(`Blob deleted: ${blobName} from container: ${containerName}`);
}

/**
 * Check if a blob exists.
 */
export async function blobExists(
  containerName: string,
  blobName: string
): Promise<boolean> {
  const containerClient = getContainerClient(containerName);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  return blockBlobClient.exists();
}

/**
 * Get blob properties.
 */
export async function getBlobProperties(
  containerName: string,
  blobName: string
): Promise<{
  contentLength: number | undefined;
  contentType: string | undefined;
  lastModified: Date | undefined;
  etag: string | undefined;
}> {
  const containerClient = getContainerClient(containerName);
  const blockBlobClient = containerClient.getBlockBlobClient(blobName);

  const properties = await blockBlobClient.getProperties();

  return {
    contentLength: properties.contentLength,
    contentType: properties.contentType,
    lastModified: properties.lastModified,
    etag: properties.etag,
  };
}

/**
 * Health check - verify the connection is working.
 */
export async function healthCheck(): Promise<boolean> {
  try {
    const client = getBlobServiceClient();
    // List containers (just the first one) to verify connectivity
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    for await (const _ of client.listContainers({ maxPageSize: 1 })) {
      break;
    }
    return true;
  } catch {
    return false;
  }
}
