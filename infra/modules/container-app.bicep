/**
 * Azure Container App Module
 *
 * Creates a Container App with User-Assigned Managed Identity and
 * environment variables for connecting to Azure services.
 *
 * This demonstrates the "DIY Service Connector" pattern where all
 * connection configuration is explicitly defined in IaC rather than
 * relying on Azure Service Connector.
 */

@description('Location for the Container App')
param location string

@description('Name of the Container App')
param containerAppName string

@description('Resource ID of the Container Apps Environment')
param containerAppsEnvironmentId string

@description('Resource ID of the User-Assigned Managed Identity')
param managedIdentityId string

@description('Client ID of the User-Assigned Managed Identity')
param managedIdentityClientId string

@description('Container image to deploy')
param containerImage string

// PostgreSQL configuration
@description('PostgreSQL server hostname')
param dbHost string

@description('PostgreSQL database name')
param dbName string

@description('PostgreSQL AAD principal (Client ID of the managed identity)')
param dbAadPrincipal string

// Storage configuration
@description('Storage account name')
param storageAccountName string

// Key Vault configuration
@description('Key Vault name')
param keyVaultName string

@description('Tags to apply to the resource')
param tags object = {}

// Create the Container App
resource containerApp 'Microsoft.App/containerApps@2024-03-01' = {
  name: containerAppName
  location: location
  tags: tags

  // Assign the User-Assigned Managed Identity
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentityId}': {}
    }
  }

  properties: {
    environmentId: containerAppsEnvironmentId
    workloadProfileName: 'Consumption'

    configuration: {
      // Ingress configuration
      ingress: {
        external: true
        targetPort: 3000
        transport: 'auto'
        allowInsecure: false
        traffic: [
          {
            latestRevision: true
            weight: 100
          }
        ]
      }

      // Active revisions mode
      activeRevisionsMode: 'Single'

      // Secrets (using Key Vault references with managed identity)
      secrets: [
        {
          name: 'sample-kv-secret'
          keyVaultUrl: 'https://${keyVaultName}.vault.azure.net/secrets/sample-secret'
          identity: managedIdentityId
        }
      ]
    }

    template: {
      containers: [
        {
          name: 'api'
          image: containerImage
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }

          // Environment variables for service connections
          // This is where the "DIY Service Connector" pattern is implemented
          env: [
            // Azure Identity - specify the User-Assigned MI client ID
            {
              name: 'AZURE_CLIENT_ID'
              value: managedIdentityClientId
            }

            // PostgreSQL configuration (non-sensitive)
            {
              name: 'DB_HOST'
              value: dbHost
            }
            {
              name: 'DB_NAME'
              value: dbName
            }
            {
              name: 'DB_PORT'
              value: '5432'
            }
            {
              name: 'DB_AAD_PRINCIPAL'
              value: dbAadPrincipal // This is the Client ID used as the PostgreSQL role name
            }
            {
              name: 'DB_SSL_REJECT_UNAUTHORIZED'
              value: 'true'
            }

            // Storage configuration
            {
              name: 'STORAGE_ACCOUNT'
              value: storageAccountName
            }
            {
              name: 'STORAGE_CONTAINER'
              value: 'sample-container'
            }

            // Key Vault configuration
            {
              name: 'KEYVAULT_NAME'
              value: keyVaultName
            }

            // Application configuration
            {
              name: 'NODE_ENV'
              value: 'production'
            }
            {
              name: 'PORT'
              value: '3000'
            }

            // Example of using a Key Vault reference as an environment variable
            {
              name: 'SAMPLE_SECRET'
              secretRef: 'sample-kv-secret'
            }
          ]

          // Health probes
          probes: [
            {
              type: 'Liveness'
              httpGet: {
                path: '/health'
                port: 3000
                scheme: 'HTTP'
              }
              initialDelaySeconds: 10
              periodSeconds: 30
              timeoutSeconds: 5
              failureThreshold: 3
            }
            {
              type: 'Readiness'
              httpGet: {
                path: '/health/detailed'
                port: 3000
                scheme: 'HTTP'
              }
              initialDelaySeconds: 5
              periodSeconds: 10
              timeoutSeconds: 5
              failureThreshold: 3
            }
          ]
        }
      ]

      // Scaling configuration
      scale: {
        minReplicas: 1
        maxReplicas: 3
        rules: [
          {
            name: 'http-scaling'
            http: {
              metadata: {
                concurrentRequests: '100'
              }
            }
          }
        ]
      }
    }
  }
}

// Outputs
@description('The FQDN of the Container App')
output fqdn string = containerApp.properties.configuration.ingress.fqdn

@description('The name of the Container App')
output name string = containerApp.name

@description('The resource ID of the Container App')
output id string = containerApp.id

@description('The latest revision name')
output latestRevisionName string = containerApp.properties.latestRevisionName
