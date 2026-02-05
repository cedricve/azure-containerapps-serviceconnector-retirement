package com.example.diyconnector;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.scheduling.annotation.EnableScheduling;

/**
 * DIY Service Connector - Java/Spring Boot Example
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
 * - AZURE_CLIENT_ID: (Optional) User-Assigned Managed Identity client ID
 */
@SpringBootApplication
@EnableScheduling
public class Application {

    public static void main(String[] args) {
        SpringApplication.run(Application.class, args);
    }
}
