/**
 * DIY Service Connector - Main Bicep Template
 *
 * This template deploys all the infrastructure needed to demonstrate
 * the DIY Service Connector pattern for Azure Container Apps.
 *
 * Resources deployed:
 * - User-Assigned Managed Identity
 * - Azure Container Apps Environment
 * - Azure Container App (with MI)
 * - Azure Database for PostgreSQL Flexible Server
 * - Azure Storage Account
 * - Azure Key Vault
 * - Role assignments for passwordless connectivity
 */

targetScope = 'resourceGroup'

// ============================================================================
// Parameters
// ============================================================================

@description('Location for all resources')
param location string = resourceGroup().location

@description('Base name for resources')
@minLength(3)
@maxLength(20)
param baseName string = 'diyconnector'

@description('Environment (dev, staging, prod)')
@allowed(['dev', 'staging', 'prod'])
param environment string = 'dev'

@description('PostgreSQL administrator login')
@secure()
param postgresAdminLogin string = 'pgadmin'

@description('PostgreSQL administrator password')
@secure()
param postgresAdminPassword string

@description('Container image to deploy')
param containerImage string = 'mcr.microsoft.com/azuredocs/containerapps-helloworld:latest'

// ============================================================================
// Variables
// ============================================================================

var resourceSuffix = '${baseName}-${environment}'
var uniqueSuffix = uniqueString(resourceGroup().id, baseName, environment)

// Storage account name must be 3-24 chars, lowercase letters and numbers only
var storageAccountName = toLower(replace('st${baseName}${uniqueSuffix}', '-', ''))
var truncatedStorageAccountName = length(storageAccountName) > 24 ? substring(storageAccountName, 0, 24) : storageAccountName

// Key Vault name must be 3-24 chars
var keyVaultName = 'kv-${baseName}-${uniqueSuffix}'
var truncatedKeyVaultName = length(keyVaultName) > 24 ? substring(keyVaultName, 0, 24) : keyVaultName

// ============================================================================
// Modules
// ============================================================================

// User-Assigned Managed Identity
module managedIdentity 'modules/managed-identity.bicep' = {
  name: 'managedIdentity'
  params: {
    location: location
    identityName: 'id-${resourceSuffix}'
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// Azure Key Vault (deployed first so we can reference it)
module keyVault 'modules/keyvault.bicep' = {
  name: 'keyVault'
  params: {
    location: location
    keyVaultName: truncatedKeyVaultName
    managedIdentityPrincipalId: managedIdentity.outputs.principalId
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// Azure Storage Account
module storage 'modules/storage.bicep' = {
  name: 'storage'
  params: {
    location: location
    storageAccountName: truncatedStorageAccountName
    managedIdentityPrincipalId: managedIdentity.outputs.principalId
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// Azure Database for PostgreSQL Flexible Server
module postgres 'modules/postgres.bicep' = {
  name: 'postgres'
  params: {
    location: location
    serverName: 'pg-${resourceSuffix}-${uniqueSuffix}'
    administratorLogin: postgresAdminLogin
    administratorPassword: postgresAdminPassword
    databaseName: 'appdb'
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// Container Apps Environment
module containerAppsEnvironment 'modules/container-apps-environment.bicep' = {
  name: 'containerAppsEnvironment'
  params: {
    location: location
    environmentName: 'cae-${resourceSuffix}'
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// Container App
module containerApp 'modules/container-app.bicep' = {
  name: 'containerApp'
  params: {
    location: location
    containerAppName: 'ca-${resourceSuffix}'
    containerAppsEnvironmentId: containerAppsEnvironment.outputs.environmentId
    managedIdentityId: managedIdentity.outputs.identityId
    managedIdentityClientId: managedIdentity.outputs.clientId
    containerImage: containerImage
    // PostgreSQL configuration
    dbHost: postgres.outputs.serverFqdn
    dbName: postgres.outputs.databaseName
    dbAadPrincipal: managedIdentity.outputs.clientId
    // Storage configuration
    storageAccountName: storage.outputs.storageAccountName
    // Key Vault configuration
    keyVaultName: keyVault.outputs.keyVaultName
    tags: {
      environment: environment
      purpose: 'diy-service-connector-demo'
    }
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('The name of the managed identity')
output managedIdentityName string = managedIdentity.outputs.identityName

@description('The client ID of the managed identity (use this for PostgreSQL role name)')
output managedIdentityClientId string = managedIdentity.outputs.clientId

@description('The principal ID of the managed identity')
output managedIdentityPrincipalId string = managedIdentity.outputs.principalId

@description('The FQDN of the PostgreSQL server')
output postgresServerFqdn string = postgres.outputs.serverFqdn

@description('The name of the PostgreSQL database')
output postgresDatabaseName string = postgres.outputs.databaseName

@description('The name of the storage account')
output storageAccountName string = storage.outputs.storageAccountName

@description('The name of the Key Vault')
output keyVaultName string = keyVault.outputs.keyVaultName

@description('The FQDN of the Container App')
output containerAppFqdn string = containerApp.outputs.fqdn

@description('SQL command to create the database role (run as AAD admin)')
output createRoleCommand string = '''
-- Run this as the AAD Admin on the PostgreSQL server
-- Connect using: psql "host=${postgresServerFqdn} dbname=${postgresDatabaseName} user=<your-aad-admin> sslmode=require"

-- Create role for the Managed Identity (use the CLIENT ID, not Object ID)
CREATE ROLE "${managedIdentityClientId}" WITH LOGIN IN ROLE azure_ad_user;

-- Grant minimal privileges
GRANT CONNECT ON DATABASE ${postgresDatabaseName} TO "${managedIdentityClientId}";
GRANT USAGE ON SCHEMA public TO "${managedIdentityClientId}";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO "${managedIdentityClientId}";
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO "${managedIdentityClientId}";
'''
