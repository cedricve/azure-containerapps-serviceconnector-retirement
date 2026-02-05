# DIY Service Connector for Azure Container Apps

> **Azure Service Connector Retirement**: This repository provides a non-production-ready blueprint for implementing the same functionality that Azure Service Connector provided, but using Infrastructure as Code (IaC) and manual identity management.
>
> Related: [microsoft/azure-container-apps#1566 - Service Connector retirement discussion](https://github.com/microsoft/azure-container-apps/issues/1566)

## Overview

Azure Service Connector automated several tasks for Container Apps:
- Wiring Managed Identity to your app
- Creating/refreshing secrets
- Stamping environment variables and Key Vault references

This repository shows you how to **implement the same outcomes yourself** — reliably and fully with IaC.

## What We're Replacing

| Service Connector Did | DIY Replacement |
|----------------------|-----------------|
| Assign Managed Identity | Bicep/Terraform + ACA identity config |
| Grant RBAC roles | Role assignments in IaC |
| Create/refresh secrets | Key Vault + references in ACA |
| Stamp env vars | ACA template configuration |
| Token management | SDK-based token acquisition at runtime |

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                          Azure Container Apps                           │
│  ┌────────────────────────────────────────────────────────────────────┐ │
│  │  Container App (with User-Assigned Managed Identity)               │ │
│  │  ┌─────────────────────────────────────────────────────────────┐   │ │
│  │  │  Node.js / Java App                                         │   │ │
│  │  │  - DefaultAzureCredential                                   │   │ │
│  │  │  - Token-as-password for PostgreSQL                         │   │ │
│  │  │  - Direct RBAC for Storage/Service Bus                      │   │ │
│  │  └─────────────────────────────────────────────────────────────┘   │ │
│  └────────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────┘
         │                    │                    │
         │ Token Auth         │ RBAC               │ Key Vault Refs
         ▼                    ▼                    ▼
┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐
│   PostgreSQL    │  │  Azure Blob     │  │   Key Vault     │
│ Flexible Server │  │    Storage      │  │                 │
│                 │  │                 │  │                 │
│ Entra ID Auth   │  │  RBAC Auth      │  │  RBAC Auth      │
└─────────────────┘  └─────────────────┘  └─────────────────┘
```

## Quick Start

### Prerequisites

- Azure CLI installed and authenticated
- Node.js 18+ or Java 17+ (for local development)
- Docker (for devcontainer)
- An Azure subscription with permissions to create resources

### 1. Clone and Setup

```bash
git clone https://github.com/cedricve/azure-containerapps-serviceconnector-retirement.git
cd azure-containerapps-serviceconnector-retirement

# Open in VS Code with devcontainer
code .
# Then: Ctrl+Shift+P -> "Dev Containers: Reopen in Container"
```

### 2. Deploy Infrastructure

```bash
# Login to Azure
az login

# Set variables
export RESOURCE_GROUP="rg-diy-connector-demo"
export LOCATION="westeurope"

# Deploy the infrastructure
cd infra
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file main.bicep \
  --parameters location=$LOCATION
```

### 3. Bootstrap PostgreSQL (One-time)

```bash
# Run the database bootstrap script
./scripts/bootstrap-postgres.sh
```

### 4. Deploy the Application

```bash
# Build and deploy to Container Apps
cd nodejs-example
az containerapp up \
  --name api-diy-connector \
  --resource-group $RESOURCE_GROUP \
  --source .
```

## Key Concepts

### 1. Identity Assignment

Assign a User-Assigned Managed Identity to your Container App:

```bicep
resource aca 'Microsoft.App/containerApps@2024-02-02' = {
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentity.id}': {}
    }
  }
}
```

### 2. PostgreSQL with Entra ID Authentication

**Critical**: For Managed Identity/Service Principal auth, the PostgreSQL database role must be named using the **Application (Client) ID**, not the Object ID or display name.

```sql
-- Run as AAD Admin on the database
CREATE ROLE "00000000-1111-2222-3333-444444444444" WITH LOGIN IN ROLE azure_ad_user;
GRANT CONNECT ON DATABASE mydb TO "00000000-1111-2222-3333-444444444444";
GRANT USAGE ON SCHEMA public TO "00000000-1111-2222-3333-444444444444";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO "00000000-1111-2222-3333-444444444444";
```

**In your code**, acquire a token and use it as the password:

**Node.js (TypeScript):**

```typescript
import { DefaultAzureCredential } from "@azure/identity";
import { Client } from "pg";

const credential = new DefaultAzureCredential();
const POSTGRES_SCOPE = "https://ossrdbms-aad.database.windows.net/.default";

const { token } = await credential.getToken(POSTGRES_SCOPE);

const client = new Client({
  host: process.env.DB_HOST,
  database: process.env.DB_NAME,
  user: process.env.DB_AAD_PRINCIPAL, // = Application (Client) ID
  password: token,                     // Token as password
  ssl: { rejectUnauthorized: true },
});
```

**Java (Spring Boot):**

```java
import com.azure.core.credential.TokenCredential;
import com.azure.core.credential.TokenRequestContext;
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;

// Scope for Azure Database for PostgreSQL
private static final String POSTGRES_SCOPE = "https://ossrdbms-aad.database.windows.net/.default";

TokenCredential credential = new DefaultAzureCredentialBuilder().build();

// Acquire token
String token = credential.getToken(new TokenRequestContext()
        .addScopes(POSTGRES_SCOPE)).block().getToken();

// Configure HikariCP DataSource
HikariConfig config = new HikariConfig();
config.setJdbcUrl("jdbc:postgresql://" + dbHost + ":5432/" + dbName);
config.setUsername(dbAadPrincipal);  // = Application (Client) ID
config.setPassword(token);            // Token as password
config.addDataSourceProperty("sslmode", "require");

DataSource dataSource = new HikariDataSource(config);
```

> **Token Renewal**: Tokens expire after ~1 hour. Your connection pool should refresh tokens before expiry. See the [nodejs-example/src/services/postgres.ts](nodejs-example/src/services/postgres.ts) or [java-example/.../PostgresDataSourceConfig.java](java-example/src/main/java/com/example/diyconnector/config/PostgresDataSourceConfig.java) for patterns that handle automatic token refresh.

### 3. Azure Storage with RBAC

No secrets needed — use `DefaultAzureCredential` with RBAC:

**Node.js:**

```typescript
import { BlobServiceClient } from "@azure/storage-blob";
import { DefaultAzureCredential } from "@azure/identity";

const credential = new DefaultAzureCredential();
const blobService = new BlobServiceClient(
  `https://${process.env.STORAGE_ACCOUNT}.blob.core.windows.net`,
  credential
);
```

**Java:**

```java
import com.azure.identity.DefaultAzureCredentialBuilder;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.BlobServiceClientBuilder;

TokenCredential credential = new DefaultAzureCredentialBuilder().build();

BlobServiceClient blobServiceClient = new BlobServiceClientBuilder()
    .endpoint("https://" + storageAccountName + ".blob.core.windows.net")
    .credential(credential)
    .buildClient();
```

Required role: `Storage Blob Data Contributor` or `Storage Blob Data Reader`

### 4. Key Vault References in ACA

Reference secrets from Key Vault directly in your Container App:

```bicep
configuration: {
  secrets: [
    {
      name: 'my-secret'
      keyVaultUrl: 'https://my-vault.vault.azure.net/secrets/my-secret'
      identity: managedIdentity.id
    }
  ]
}
```

Required role: `Key Vault Secrets User` (RBAC mode)

## Project Structure

```
.
├── README.md
├── .devcontainer/
│   ├── devcontainer.json
│   └── Dockerfile
├── nodejs-example/
│   ├── src/
│   │   ├── index.ts
│   │   ├── services/
│   │   │   ├── postgres.ts
│   │   │   ├── storage.ts
│   │   │   └── keyvault.ts
│   │   └── utils/
│   │       └── credential.ts
│   ├── package.json
│   ├── tsconfig.json
│   └── Dockerfile
├── java-example/
│   ├── src/main/java/com/example/diyconnector/
│   │   ├── Application.java
│   │   ├── config/
│   │   │   └── AzureCredentialConfig.java
│   │   ├── service/
│   │   │   ├── PostgresService.java
│   │   │   ├── StorageService.java
│   │   │   └── KeyVaultService.java
│   │   └── controller/
│   │       └── DemoController.java
│   ├── src/main/resources/
│   │   └── application.properties
│   ├── pom.xml
│   └── Dockerfile
├── infra/
│   ├── main.bicep
│   ├── modules/
│   │   ├── managed-identity.bicep
│   │   ├── container-app.bicep
│   │   ├── postgres.bicep
│   │   ├── storage.bicep
│   │   └── keyvault.bicep
│   └── parameters.json
└── scripts/
    ├── bootstrap-postgres.sh
    └── deploy.sh
```

## Migration Checklist

- [ ] Assign Managed Identity to ACA; grant RBAC on Key Vault and target services
- [ ] Create PostgreSQL DB role named `{AppId/ClientId}` with `LOGIN IN ROLE azure_ad_user`
- [ ] Put endpoints/db names in ACA env vars; keep secrets in Key Vault
- [ ] In code, obtain token at runtime and use it as password; username = DB role name
- [ ] Configure VNet + Private Endpoints + Private DNS where needed
- [ ] Automate with IaC + one bootstrap SQL step

## Common Pitfalls

### 1. Wrong PostgreSQL Role Name

**Problem**: "role does not exist" error

**Solution**: The role must be named using the **Application (Client) ID** of the Managed Identity, not the Object ID or display name.

```bash
# Get the correct ID
az identity show --name my-identity --resource-group my-rg --query clientId -o tsv
```

### 2. Key Vault RBAC Mode

**Problem**: 403 errors accessing Key Vault

**Solution**: Newer Key Vault instances default to RBAC mode. Ensure your identity has the `Key Vault Secrets User` role, not just access policies.

### 3. Token Expiration

**Problem**: Connections fail after ~1 hour

**Solution**: Tokens expire. Your connection pool should refresh tokens before expiry. See:
- **Node.js**: [nodejs-example/src/services/postgres.ts](nodejs-example/src/services/postgres.ts)
- **Java**: [java-example/.../PostgresDataSourceConfig.java](java-example/src/main/java/com/example/diyconnector/config/PostgresDataSourceConfig.java)

### 4. IaC Drift with Service Connector

**Problem**: Pulumi/ARM deploys wipe out Service Connector settings

**Solution**: This DIY approach avoids that footgun — nothing "out of band" modifies your ACA config.

## Environment Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `DB_HOST` | PostgreSQL server hostname | `mypgflex.postgres.database.azure.com` |
| `DB_NAME` | Database name | `backoffice` |
| `DB_PORT` | PostgreSQL port | `5432` |
| `DB_AAD_PRINCIPAL` | Application (Client) ID of the MI | `00000000-1111-2222-3333-444444444444` |
| `STORAGE_ACCOUNT` | Storage account name | `mystorageaccount` |
| `KEYVAULT_NAME` | Key Vault name | `my-keyvault` |

## Contributing

Contributions are welcome! Please read the [Contributing Guide](CONTRIBUTING.md) for details.

## License

MIT License - see [LICENSE](LICENSE) for details.

## References

- [GitHub Issue: Service Connector Retirement Discussion](https://github.com/microsoft/azure-container-apps/issues/1566)
- [Azure Container Apps Documentation](https://learn.microsoft.com/en-us/azure/container-apps/)
- [Azure Database for PostgreSQL - Microsoft Entra authentication](https://learn.microsoft.com/en-us/azure/postgresql/flexible-server/concepts-azure-ad-authentication)
- [Azure Identity SDK for JavaScript](https://learn.microsoft.com/en-us/javascript/api/overview/azure/identity-readme)
- [Azure Identity SDK for Java](https://learn.microsoft.com/en-us/java/api/overview/azure/identity-readme)
- [Spring Cloud Azure](https://learn.microsoft.com/en-us/azure/developer/java/spring-framework/)
- [Key Vault RBAC Migration](https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-migration)
