package com.example.diyconnector.service;

import com.azure.core.credential.TokenCredential;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.BlobServiceClientBuilder;
import com.azure.storage.blob.models.BlobItem;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Service;

import jakarta.annotation.PostConstruct;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Azure Storage Service with Managed Identity Authentication
 *
 * This service demonstrates how to connect to Azure Blob Storage using
 * DefaultAzureCredential and RBAC (no connection strings or secrets needed).
 *
 * Required RBAC role: Storage Blob Data Contributor (or Reader for read-only)
 */
@Service
@ConditionalOnProperty(name = "storage.account-name")
public class StorageService {

    private static final Logger logger = LoggerFactory.getLogger(StorageService.class);

    @Value("${storage.account-name}")
    private String storageAccountName;

    @Value("${storage.default-container:default}")
    private String defaultContainer;

    private final TokenCredential credential;
    private BlobServiceClient blobServiceClient;

    public StorageService(TokenCredential credential) {
        this.credential = credential;
    }

    @PostConstruct
    public void init() {
        String endpoint = String.format("https://%s.blob.core.windows.net", storageAccountName);
        this.blobServiceClient = new BlobServiceClientBuilder()
                .endpoint(endpoint)
                .credential(credential)
                .buildClient();
        logger.info("Azure Blob Storage client initialized for account: {}", storageAccountName);
    }

    /**
     * List blobs in a container.
     */
    public List<String> listBlobs(String containerName, String prefix) {
        BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(
                containerName != null ? containerName : defaultContainer);

        List<String> blobs = new ArrayList<>();
        for (BlobItem blob : containerClient.listBlobs()) {
            if (prefix == null || blob.getName().startsWith(prefix)) {
                blobs.add(blob.getName());
            }
        }
        return blobs;
    }

    /**
     * Upload a blob.
     */
    public Map<String, Object> uploadBlob(String containerName, String blobName, String content) {
        Map<String, Object> result = new HashMap<>();

        try {
            BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(
                    containerName != null ? containerName : defaultContainer);

            // Create container if it doesn't exist
            if (!containerClient.exists()) {
                containerClient.create();
            }

            byte[] data = content.getBytes(StandardCharsets.UTF_8);
            containerClient.getBlobClient(blobName)
                    .upload(new ByteArrayInputStream(data), data.length, true);

            result.put("success", true);
            result.put("blobName", blobName);
            result.put("container", containerClient.getBlobContainerName());
            result.put("url", containerClient.getBlobClient(blobName).getBlobUrl());

            logger.info("Blob uploaded: {} to container: {}", blobName, containerClient.getBlobContainerName());
        } catch (Exception e) {
            logger.error("Failed to upload blob", e);
            result.put("success", false);
            result.put("error", e.getMessage());
        }

        return result;
    }

    /**
     * Download a blob as a string.
     */
    public String downloadBlobAsString(String containerName, String blobName) {
        BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(
                containerName != null ? containerName : defaultContainer);

        ByteArrayOutputStream outputStream = new ByteArrayOutputStream();
        containerClient.getBlobClient(blobName).downloadStream(outputStream);
        return outputStream.toString(StandardCharsets.UTF_8);
    }

    /**
     * Delete a blob.
     */
    public void deleteBlob(String containerName, String blobName) {
        BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(
                containerName != null ? containerName : defaultContainer);
        containerClient.getBlobClient(blobName).deleteIfExists();
        logger.info("Blob deleted: {} from container: {}", blobName, containerClient.getBlobContainerName());
    }

    /**
     * Check if a blob exists.
     */
    public boolean blobExists(String containerName, String blobName) {
        BlobContainerClient containerClient = blobServiceClient.getBlobContainerClient(
                containerName != null ? containerName : defaultContainer);
        return containerClient.getBlobClient(blobName).exists();
    }

    /**
     * Health check - verify the connection is working.
     */
    public boolean healthCheck() {
        try {
            // List containers (just to verify connectivity)
            blobServiceClient.listBlobContainers().iterator().hasNext();
            return true;
        } catch (Exception e) {
            logger.warn("Storage health check failed", e);
            return false;
        }
    }

    /**
     * Get storage account name.
     */
    public String getStorageAccountName() {
        return storageAccountName;
    }
}
