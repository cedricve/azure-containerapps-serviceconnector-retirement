package com.example.diyconnector.controller;

import com.example.diyconnector.service.KeyVaultService;
import com.example.diyconnector.service.PostgresService;
import com.example.diyconnector.service.StorageService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Demo Controller exposing REST endpoints for testing Azure service connections.
 */
@RestController
public class DemoController {

    @Value("${db.host:Not configured}")
    private String dbHost;

    @Value("${db.name:Not configured}")
    private String dbName;

    @Value("${db.port:5432}")
    private String dbPort;

    @Value("${db.aad-principal:Not configured}")
    private String dbAadPrincipal;

    @Value("${storage.account-name:Not configured}")
    private String storageAccount;

    @Value("${keyvault.name:Not configured}")
    private String keyVaultName;

    @Value("${azure.client-id:}")
    private String azureClientId;

    @Autowired(required = false)
    private PostgresService postgresService;

    @Autowired(required = false)
    private StorageService storageService;

    @Autowired(required = false)
    private KeyVaultService keyVaultService;

    // ========================================================================
    // Health Endpoints
    // ========================================================================

    @GetMapping("/health")
    public Map<String, Object> health() {
        Map<String, Object> result = new HashMap<>();
        result.put("status", "healthy");
        result.put("timestamp", Instant.now().toString());
        return result;
    }

    @GetMapping("/health/detailed")
    public ResponseEntity<Map<String, Object>> detailedHealth() {
        Map<String, Object> result = new HashMap<>();
        Map<String, Object> checks = new HashMap<>();

        // PostgreSQL
        if (postgresService != null) {
            checks.put("postgresql", Map.of("healthy", postgresService.healthCheck()));
        } else {
            checks.put("postgresql", Map.of("healthy", false, "error", "Not configured"));
        }

        // Storage
        if (storageService != null) {
            checks.put("storage", Map.of("healthy", storageService.healthCheck()));
        } else {
            checks.put("storage", Map.of("healthy", false, "error", "Not configured"));
        }

        // Key Vault
        if (keyVaultService != null) {
            checks.put("keyvault", Map.of("healthy", keyVaultService.healthCheck()));
        } else {
            checks.put("keyvault", Map.of("healthy", false, "error", "Not configured"));
        }

        boolean allHealthy = checks.values().stream()
                .allMatch(c -> Boolean.TRUE.equals(((Map<?, ?>) c).get("healthy")));

        result.put("status", allHealthy ? "healthy" : "unhealthy");
        result.put("timestamp", Instant.now().toString());
        result.put("checks", checks);

        return ResponseEntity.status(allHealthy ? 200 : 503).body(result);
    }

    // ========================================================================
    // PostgreSQL Endpoints
    // ========================================================================

    @GetMapping("/api/postgres/test")
    public ResponseEntity<Map<String, Object>> testPostgres() {
        if (postgresService == null) {
            return ResponseEntity.status(503).body(Map.of(
                    "success", false,
                    "error", "PostgreSQL not configured",
                    "hint", "Ensure DB_HOST, DB_NAME, DB_PORT, and DB_AAD_PRINCIPAL are configured"
            ));
        }
        return ResponseEntity.ok(postgresService.testConnection());
    }

    @GetMapping("/api/postgres/info")
    public ResponseEntity<Map<String, Object>> postgresInfo() {
        if (postgresService == null) {
            return ResponseEntity.status(503).body(Map.of("success", false, "error", "PostgreSQL not configured"));
        }
        return ResponseEntity.ok(postgresService.getDatabaseInfo());
    }

    @PostMapping("/api/postgres/query")
    public ResponseEntity<Map<String, Object>> postgresQuery(@RequestBody Map<String, String> request) {
        if (postgresService == null) {
            return ResponseEntity.status(503).body(Map.of("success", false, "error", "PostgreSQL not configured"));
        }
        String sql = request.get("query");
        if (sql == null || sql.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Query is required"));
        }
        return ResponseEntity.ok(postgresService.executeQuery(sql));
    }

    // ========================================================================
    // Storage Endpoints
    // ========================================================================

    @GetMapping("/api/storage/{container}")
    public ResponseEntity<Map<String, Object>> listBlobs(
            @PathVariable String container,
            @RequestParam(required = false) String prefix) {
        if (storageService == null) {
            return ResponseEntity.status(503).body(Map.of(
                    "success", false,
                    "error", "Storage not configured",
                    "hint", "Ensure STORAGE_ACCOUNT is configured and the identity has Storage Blob Data Contributor role"
            ));
        }

        try {
            List<String> blobs = storageService.listBlobs(container, prefix);
            return ResponseEntity.ok(Map.of(
                    "success", true,
                    "container", container,
                    "blobs", blobs,
                    "count", blobs.size()
            ));
        } catch (Exception e) {
            return ResponseEntity.status(500).body(Map.of("success", false, "error", e.getMessage()));
        }
    }

    @PostMapping("/api/storage/{container}/{blobName}")
    public ResponseEntity<Map<String, Object>> uploadBlob(
            @PathVariable String container,
            @PathVariable String blobName,
            @RequestBody String content) {
        if (storageService == null) {
            return ResponseEntity.status(503).body(Map.of("success", false, "error", "Storage not configured"));
        }
        return ResponseEntity.ok(storageService.uploadBlob(container, blobName, content));
    }

    @GetMapping("/api/storage/{container}/{blobName}")
    public ResponseEntity<Map<String, Object>> downloadBlob(
            @PathVariable String container,
            @PathVariable String blobName) {
        if (storageService == null) {
            return ResponseEntity.status(503).body(Map.of("success", false, "error", "Storage not configured"));
        }

        try {
            String content = storageService.downloadBlobAsString(container, blobName);
            return ResponseEntity.ok(Map.of("success", true, "content", content));
        } catch (Exception e) {
            return ResponseEntity.status(500).body(Map.of("success", false, "error", e.getMessage()));
        }
    }

    // ========================================================================
    // Key Vault Endpoints
    // ========================================================================

    @GetMapping("/api/keyvault")
    public ResponseEntity<Map<String, Object>> listSecrets() {
        if (keyVaultService == null) {
            return ResponseEntity.status(503).body(Map.of(
                    "success", false,
                    "error", "Key Vault not configured",
                    "hint", "Ensure KEYVAULT_NAME is configured and the identity has Key Vault Secrets User role (RBAC)"
            ));
        }

        try {
            List<String> secrets = keyVaultService.listSecrets();
            return ResponseEntity.ok(Map.of(
                    "success", true,
                    "secrets", secrets,
                    "count", secrets.size()
            ));
        } catch (Exception e) {
            return ResponseEntity.status(500).body(Map.of("success", false, "error", e.getMessage()));
        }
    }

    @GetMapping("/api/keyvault/{secretName}")
    public ResponseEntity<Map<String, Object>> getSecret(@PathVariable String secretName) {
        if (keyVaultService == null) {
            return ResponseEntity.status(503).body(Map.of("success", false, "error", "Key Vault not configured"));
        }
        return ResponseEntity.ok(keyVaultService.getSecretWithMetadata(secretName));
    }

    // ========================================================================
    // Info Endpoint
    // ========================================================================

    @GetMapping("/api/info")
    public Map<String, Object> info() {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("app", "diy-service-connector-java");
        result.put("version", "1.0.0");

        Map<String, Object> config = new LinkedHashMap<>();

        // PostgreSQL config
        Map<String, String> pgConfig = new LinkedHashMap<>();
        pgConfig.put("host", dbHost);
        pgConfig.put("database", dbName);
        pgConfig.put("port", dbPort);
        pgConfig.put("aadPrincipal", maskString(dbAadPrincipal));
        config.put("postgresql", pgConfig);

        // Storage config
        Map<String, String> storageConfig = new LinkedHashMap<>();
        storageConfig.put("account", storageAccount);
        config.put("storage", storageConfig);

        // Key Vault config
        Map<String, String> kvConfig = new LinkedHashMap<>();
        kvConfig.put("name", keyVaultName);
        config.put("keyVault", kvConfig);

        // Identity config
        Map<String, String> identityConfig = new LinkedHashMap<>();
        identityConfig.put("clientId", azureClientId != null && !azureClientId.isEmpty()
                ? maskString(azureClientId)
                : "Using DefaultAzureCredential");
        config.put("identity", identityConfig);

        result.put("configuration", config);

        // Documentation
        Map<String, String> docs = new LinkedHashMap<>();
        docs.put("postgresql",
                "For PostgreSQL, the app uses token-as-password authentication. " +
                "The DB_AAD_PRINCIPAL must be the Application (Client) ID of the Managed Identity, " +
                "matching the PostgreSQL role created with CREATE ROLE '<clientId>' WITH LOGIN IN ROLE azure_ad_user;");
        docs.put("storage",
                "For Storage, the app uses RBAC with DefaultAzureCredential. " +
                "The identity needs Storage Blob Data Contributor (or Reader) role.");
        docs.put("keyVault",
                "For Key Vault, the app uses RBAC with DefaultAzureCredential. " +
                "The identity needs Key Vault Secrets User role. Note that newer vaults default to RBAC mode.");
        result.put("documentation", docs);

        return result;
    }

    private String maskString(String value) {
        if (value == null || value.equals("Not configured") || value.length() < 8) {
            return value;
        }
        return value.substring(0, 8) + "...";
    }
}
