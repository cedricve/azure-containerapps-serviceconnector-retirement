package com.example.diyconnector.service;

import com.azure.core.credential.TokenCredential;
import com.azure.security.keyvault.secrets.SecretClient;
import com.azure.security.keyvault.secrets.SecretClientBuilder;
import com.azure.security.keyvault.secrets.models.KeyVaultSecret;
import com.azure.security.keyvault.secrets.models.SecretProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Service;

import jakarta.annotation.PostConstruct;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Azure Key Vault Service with Managed Identity Authentication
 *
 * This service demonstrates how to connect to Azure Key Vault using
 * DefaultAzureCredential and RBAC.
 *
 * Required RBAC role: Key Vault Secrets User (for reading secrets)
 *
 * IMPORTANT: Newer Key Vault instances default to RBAC mode. If you encounter
 * 403 errors, ensure your Managed Identity has the appropriate RBAC role, not
 * just access policies.
 */
@Service
@ConditionalOnProperty(name = "keyvault.name")
public class KeyVaultService {

    private static final Logger logger = LoggerFactory.getLogger(KeyVaultService.class);

    @Value("${keyvault.name}")
    private String keyVaultName;

    private final TokenCredential credential;
    private SecretClient secretClient;

    public KeyVaultService(TokenCredential credential) {
        this.credential = credential;
    }

    @PostConstruct
    public void init() {
        String vaultUrl = String.format("https://%s.vault.azure.net", keyVaultName);
        this.secretClient = new SecretClientBuilder()
                .vaultUrl(vaultUrl)
                .credential(credential)
                .buildClient();
        logger.info("Azure Key Vault client initialized for vault: {}", keyVaultName);
    }

    /**
     * Get a secret from Key Vault.
     */
    public String getSecret(String secretName) {
        KeyVaultSecret secret = secretClient.getSecret(secretName);
        return secret.getValue();
    }

    /**
     * Get a secret with full metadata.
     */
    public Map<String, Object> getSecretWithMetadata(String secretName) {
        Map<String, Object> result = new HashMap<>();

        try {
            KeyVaultSecret secret = secretClient.getSecret(secretName);
            SecretProperties props = secret.getProperties();

            result.put("name", secretName);
            result.put("value", "[REDACTED]"); // Don't expose actual value via API
            result.put("contentType", props.getContentType());
            result.put("createdOn", props.getCreatedOn());
            result.put("updatedOn", props.getUpdatedOn());
            result.put("expiresOn", props.getExpiresOn());
            result.put("enabled", props.isEnabled());
            result.put("success", true);
        } catch (Exception e) {
            logger.error("Failed to get secret: {}", secretName, e);
            result.put("success", false);
            result.put("error", e.getMessage());
        }

        return result;
    }

    /**
     * Set a secret in Key Vault.
     */
    public Map<String, Object> setSecret(String secretName, String value) {
        Map<String, Object> result = new HashMap<>();

        try {
            KeyVaultSecret secret = secretClient.setSecret(secretName, value);
            result.put("success", true);
            result.put("name", secret.getName());
            result.put("id", secret.getId());
            logger.info("Secret set: {}", secretName);
        } catch (Exception e) {
            logger.error("Failed to set secret: {}", secretName, e);
            result.put("success", false);
            result.put("error", e.getMessage());
        }

        return result;
    }

    /**
     * List all secrets in the vault (names only, not values).
     */
    public List<String> listSecrets() {
        List<String> secrets = new ArrayList<>();
        for (SecretProperties props : secretClient.listPropertiesOfSecrets()) {
            secrets.add(props.getName());
        }
        return secrets;
    }

    /**
     * Check if a secret exists.
     */
    public boolean secretExists(String secretName) {
        try {
            secretClient.getSecret(secretName);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    /**
     * Health check - verify the connection is working.
     */
    public boolean healthCheck() {
        try {
            // List secrets (just to verify connectivity)
            secretClient.listPropertiesOfSecrets().iterator().hasNext();
            return true;
        } catch (Exception e) {
            logger.warn("Key Vault health check failed", e);
            return false;
        }
    }

    /**
     * Get Key Vault name.
     */
    public String getKeyVaultName() {
        return keyVaultName;
    }
}
