/**
 * Azure Container Apps Environment Module
 *
 * Creates an Azure Container Apps Environment which is the hosting
 * environment for Container Apps.
 *
 * For production, consider:
 * - VNet integration for network isolation
 * - Log Analytics workspace for monitoring
 * - Zone redundancy for high availability
 */

@description('Location for the Container Apps Environment')
param location string

@description('Name of the Container Apps Environment')
param environmentName string

@description('Tags to apply to the resource')
param tags object = {}

// Create Log Analytics workspace for monitoring
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: '${environmentName}-logs'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

// Create the Container Apps Environment
resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: environmentName
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalytics.properties.customerId
        sharedKey: logAnalytics.listKeys().primarySharedKey
      }
    }
    // Workload profiles (Consumption plan)
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
    // Zone redundancy (enable for production)
    zoneRedundant: false
  }
}

// Outputs
@description('The resource ID of the Container Apps Environment')
output environmentId string = containerAppsEnvironment.id

@description('The name of the Container Apps Environment')
output environmentName string = containerAppsEnvironment.name

@description('The default domain of the Container Apps Environment')
output defaultDomain string = containerAppsEnvironment.properties.defaultDomain

@description('The Log Analytics workspace ID')
output logAnalyticsWorkspaceId string = logAnalytics.id
