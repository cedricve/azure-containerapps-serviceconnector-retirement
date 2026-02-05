/**
 * Azure Key Vault Module
 *
 * Creates an Azure Key Vault with RBAC mode enabled and grants
 * the managed identity the "Key Vault Secrets User" role.
 *
 * IMPORTANT: This vault uses RBAC authorization (default for newer vaults).
 * Access policies are not used.
 */

@description('Location for the Key Vault')
param location string

@description('Name of the Key Vault')
param keyVaultName string

@description('Principal ID of the managed identity to grant access')
param managedIdentityPrincipalId string

@description('Tags to apply to the resource')
param tags object = {}

// Key Vault Secrets User role definition ID
var keyVaultSecretsUserRoleId = '4633458b-17de-408a-b874-0445c86b69e6'

// Create the Key Vault with RBAC authorization
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    sku: {
      family: 'A'
      name: 'standard'
    }
    tenantId: subscription().tenantId
    // Enable RBAC authorization (no access policies)
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enablePurgeProtection: false // Set to true for production
    publicNetworkAccess: 'Enabled' // Configure for private access in production
  }
}

// Grant the managed identity "Key Vault Secrets User" role
resource keyVaultRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(keyVault.id, managedIdentityPrincipalId, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    principalId: managedIdentityPrincipalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRoleId)
    principalType: 'ServicePrincipal'
  }
}

// Create a sample secret for testing
resource sampleSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'sample-secret'
  properties: {
    value: 'This is a sample secret for testing the DIY Service Connector pattern'
    contentType: 'text/plain'
    attributes: {
      enabled: true
    }
  }
}

// Outputs
@description('The name of the Key Vault')
output keyVaultName string = keyVault.name

@description('The resource ID of the Key Vault')
output keyVaultId string = keyVault.id

@description('The URI of the Key Vault')
output keyVaultUri string = keyVault.properties.vaultUri
