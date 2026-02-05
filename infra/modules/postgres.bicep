/**
 * Azure Database for PostgreSQL Flexible Server Module
 *
 * Creates a PostgreSQL Flexible Server with Azure AD authentication enabled.
 *
 * IMPORTANT: After deployment, you must:
 * 1. Set an Azure AD administrator on the server
 * 2. Create a database role for the managed identity using:
 *    CREATE ROLE "<clientId>" WITH LOGIN IN ROLE azure_ad_user;
 *
 * The database role name MUST be the Application (Client) ID of the managed identity,
 * NOT the Object ID or display name.
 */

@description('Location for the PostgreSQL server')
param location string

@description('Name of the PostgreSQL server')
param serverName string

@description('Administrator login name')
@secure()
param administratorLogin string

@description('Administrator password')
@secure()
param administratorPassword string

@description('Name of the database to create')
param databaseName string = 'appdb'

@description('PostgreSQL version')
@allowed(['14', '15', '16'])
param postgresVersion string = '16'

@description('SKU name (e.g., Standard_B1ms, Standard_D2s_v3)')
param skuName string = 'Standard_B1ms'

@description('SKU tier')
@allowed(['Burstable', 'GeneralPurpose', 'MemoryOptimized'])
param skuTier string = 'Burstable'

@description('Storage size in GB')
param storageSizeGB int = 32

@description('Tags to apply to the resource')
param tags object = {}

// Create the PostgreSQL Flexible Server
resource postgresServer 'Microsoft.DBforPostgreSQL/flexibleServers@2023-06-01-preview' = {
  name: serverName
  location: location
  tags: tags
  sku: {
    name: skuName
    tier: skuTier
  }
  properties: {
    version: postgresVersion
    administratorLogin: administratorLogin
    administratorLoginPassword: administratorPassword
    storage: {
      storageSizeGB: storageSizeGB
    }
    backup: {
      backupRetentionDays: 7
      geoRedundantBackup: 'Disabled'
    }
    highAvailability: {
      mode: 'Disabled'
    }
    // Authentication configuration
    authConfig: {
      activeDirectoryAuth: 'Enabled'
      passwordAuth: 'Enabled' // Keep password auth for initial admin setup
    }
  }
}

// Create the database
resource database 'Microsoft.DBforPostgreSQL/flexibleServers/databases@2023-06-01-preview' = {
  parent: postgresServer
  name: databaseName
  properties: {
    charset: 'UTF8'
    collation: 'en_US.utf8'
  }
}

// Firewall rule to allow Azure services (for Container Apps)
// In production, use VNet integration and private endpoints instead
resource firewallRuleAzure 'Microsoft.DBforPostgreSQL/flexibleServers/firewallRules@2023-06-01-preview' = {
  parent: postgresServer
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

// Firewall rule to allow all IPs (FOR DEMO ONLY - restrict in production!)
resource firewallRuleAll 'Microsoft.DBforPostgreSQL/flexibleServers/firewallRules@2023-06-01-preview' = {
  parent: postgresServer
  name: 'AllowAll'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '255.255.255.255'
  }
}

// Enable the pgcrypto extension (commonly needed)
resource pgcryptoExtension 'Microsoft.DBforPostgreSQL/flexibleServers/configurations@2023-06-01-preview' = {
  parent: postgresServer
  name: 'azure.extensions'
  properties: {
    value: 'PG_TRGM,PGCRYPTO,UUID-OSSP'
    source: 'user-override'
  }
}

// Outputs
@description('The FQDN of the PostgreSQL server')
output serverFqdn string = postgresServer.properties.fullyQualifiedDomainName

@description('The name of the PostgreSQL server')
output serverName string = postgresServer.name

@description('The resource ID of the PostgreSQL server')
output serverId string = postgresServer.id

@description('The name of the database')
output databaseName string = database.name

@description('Connection string template (replace <token> with the access token)')
output connectionStringTemplate string = 'postgresql://<clientId>:<token>@${postgresServer.properties.fullyQualifiedDomainName}:5432/${database.name}?sslmode=require'
