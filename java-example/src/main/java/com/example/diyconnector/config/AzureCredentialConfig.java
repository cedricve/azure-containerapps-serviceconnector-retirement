package com.example.diyconnector.config;

import com.azure.core.credential.TokenCredential;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.identity.ManagedIdentityCredentialBuilder;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Azure Credential Configuration
 *
 * Provides a centralized TokenCredential bean for Azure SDK clients.
 * Uses ManagedIdentityCredential when a client ID is provided (User-Assigned MI),
 * otherwise falls back to DefaultAzureCredential.
 */
@Configuration
public class AzureCredentialConfig {

    private static final Logger logger = LoggerFactory.getLogger(AzureCredentialConfig.class);

    @Value("${azure.client-id:}")
    private String managedIdentityClientId;

    /**
     * Creates and configures the TokenCredential bean.
     *
     * In Azure Container Apps with User-Assigned Managed Identity, AZURE_CLIENT_ID
     * should be set to the client ID of the identity.
     *
     * Locally, DefaultAzureCredential will use Azure CLI credentials.
     */
    @Bean
    public TokenCredential azureCredential() {
        if (managedIdentityClientId != null && !managedIdentityClientId.isEmpty()) {
            logger.info("Using ManagedIdentityCredential with client ID: {}", 
                managedIdentityClientId.substring(0, Math.min(8, managedIdentityClientId.length())) + "...");
            return new ManagedIdentityCredentialBuilder()
                    .clientId(managedIdentityClientId)
                    .build();
        } else {
            logger.info("Using DefaultAzureCredential");
            return new DefaultAzureCredentialBuilder().build();
        }
    }
}
