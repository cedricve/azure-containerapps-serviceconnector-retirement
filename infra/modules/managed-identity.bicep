/**
 * User-Assigned Managed Identity Module
 *
 * Creates a User-Assigned Managed Identity that can be shared across
 * multiple Azure resources (Container Apps, VMs, etc.).
 */

@description('Location for the managed identity')
param location string

@description('Name of the managed identity')
param identityName string

@description('Tags to apply to the resource')
param tags object = {}

// Create the User-Assigned Managed Identity
resource managedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: identityName
  location: location
  tags: tags
}

// Outputs
@description('The resource ID of the managed identity')
output identityId string = managedIdentity.id

@description('The name of the managed identity')
output identityName string = managedIdentity.name

@description('The client ID of the managed identity (Application ID)')
output clientId string = managedIdentity.properties.clientId

@description('The principal ID of the managed identity (Object ID)')
output principalId string = managedIdentity.properties.principalId

@description('The tenant ID of the managed identity')
output tenantId string = managedIdentity.properties.tenantId
