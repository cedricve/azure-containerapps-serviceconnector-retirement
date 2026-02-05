#!/bin/bash
#
# Deploy DIY Service Connector Demo
#
# This script deploys the complete infrastructure and application
# for demonstrating the DIY Service Connector pattern.
#
# Prerequisites:
# - Azure CLI installed and logged in
# - Docker installed (for building the container image)
#
# Usage:
#   ./deploy.sh [options]
#
# Options:
#   -g, --resource-group    Resource group name (default: rg-diy-connector-demo)
#   -l, --location          Azure region (default: westeurope)
#   -e, --environment       Environment name: dev, staging, prod (default: dev)
#   -n, --name              Base name for resources (default: diyconnector)
#   --skip-infra            Skip infrastructure deployment
#   --skip-app              Skip application deployment
#   --skip-bootstrap        Skip PostgreSQL bootstrap
#   -h, --help              Show this help message

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to print colored messages
log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_section() { echo -e "\n${BLUE}=== $1 ===${NC}\n"; }

# Default values
RESOURCE_GROUP="rg-diy-connector-demo"
LOCATION="westeurope"
ENVIRONMENT="dev"
BASE_NAME="diyconnector"
SKIP_INFRA=false
SKIP_APP=false
SKIP_BOOTSTRAP=false

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -g|--resource-group)
            RESOURCE_GROUP="$2"
            shift 2
            ;;
        -l|--location)
            LOCATION="$2"
            shift 2
            ;;
        -e|--environment)
            ENVIRONMENT="$2"
            shift 2
            ;;
        -n|--name)
            BASE_NAME="$2"
            shift 2
            ;;
        --skip-infra)
            SKIP_INFRA=true
            shift
            ;;
        --skip-app)
            SKIP_APP=true
            shift
            ;;
        --skip-bootstrap)
            SKIP_BOOTSTRAP=true
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  -g, --resource-group    Resource group name (default: rg-diy-connector-demo)"
            echo "  -l, --location          Azure region (default: westeurope)"
            echo "  -e, --environment       Environment name: dev, staging, prod (default: dev)"
            echo "  -n, --name              Base name for resources (default: diyconnector)"
            echo "  --skip-infra            Skip infrastructure deployment"
            echo "  --skip-app              Skip application deployment"
            echo "  --skip-bootstrap        Skip PostgreSQL bootstrap"
            echo "  -h, --help              Show this help message"
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

log_section "DIY Service Connector Demo Deployment"
log_info "Resource Group: $RESOURCE_GROUP"
log_info "Location: $LOCATION"
log_info "Environment: $ENVIRONMENT"
log_info "Base Name: $BASE_NAME"

# Check prerequisites
log_section "Checking Prerequisites"

if ! command -v az &> /dev/null; then
    log_error "Azure CLI is not installed. Please install it first."
    exit 1
fi
log_info "✅ Azure CLI installed"

if ! az account show &> /dev/null; then
    log_error "Not logged in to Azure. Run 'az login' first."
    exit 1
fi
log_info "✅ Logged in to Azure"

SUBSCRIPTION=$(az account show --query name -o tsv)
log_info "Using subscription: $SUBSCRIPTION"

# Create resource group if it doesn't exist
log_section "Setting Up Resource Group"

if az group show --name "$RESOURCE_GROUP" &> /dev/null; then
    log_info "Resource group '$RESOURCE_GROUP' already exists"
else
    log_info "Creating resource group '$RESOURCE_GROUP'..."
    az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --output none
    log_info "✅ Resource group created"
fi

# Deploy infrastructure
if [ "$SKIP_INFRA" = false ]; then
    log_section "Deploying Infrastructure"

    # Generate a random password for PostgreSQL admin
    PG_ADMIN_PASSWORD=$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 20)
    
    log_info "Deploying Bicep template..."
    DEPLOYMENT_OUTPUT=$(az deployment group create \
        --resource-group "$RESOURCE_GROUP" \
        --template-file "$PROJECT_DIR/infra/main.bicep" \
        --parameters \
            baseName="$BASE_NAME" \
            environment="$ENVIRONMENT" \
            location="$LOCATION" \
            postgresAdminPassword="$PG_ADMIN_PASSWORD" \
        --query properties.outputs \
        --output json)

    # Extract outputs
    MI_CLIENT_ID=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.managedIdentityClientId.value')
    MI_PRINCIPAL_ID=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.managedIdentityPrincipalId.value')
    PG_FQDN=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.postgresServerFqdn.value')
    PG_DB=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.postgresDatabaseName.value')
    STORAGE_ACCOUNT=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.storageAccountName.value')
    KV_NAME=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.keyVaultName.value')
    APP_FQDN=$(echo "$DEPLOYMENT_OUTPUT" | jq -r '.containerAppFqdn.value')

    log_info "✅ Infrastructure deployed"
    echo ""
    log_info "Deployment Outputs:"
    log_info "  Managed Identity Client ID: $MI_CLIENT_ID"
    log_info "  PostgreSQL FQDN: $PG_FQDN"
    log_info "  PostgreSQL Database: $PG_DB"
    log_info "  Storage Account: $STORAGE_ACCOUNT"
    log_info "  Key Vault: $KV_NAME"
    log_info "  Container App FQDN: $APP_FQDN"

    # Save outputs to a file for later use
    cat > "$PROJECT_DIR/.deployment-outputs.json" << EOF
{
    "managedIdentityClientId": "$MI_CLIENT_ID",
    "managedIdentityPrincipalId": "$MI_PRINCIPAL_ID",
    "postgresServerFqdn": "$PG_FQDN",
    "postgresDatabaseName": "$PG_DB",
    "storageAccountName": "$STORAGE_ACCOUNT",
    "keyVaultName": "$KV_NAME",
    "containerAppFqdn": "$APP_FQDN",
    "postgresAdminPassword": "$PG_ADMIN_PASSWORD"
}
EOF
    log_info "Outputs saved to .deployment-outputs.json"
else
    log_info "Skipping infrastructure deployment"
    
    # Load outputs from file
    if [ -f "$PROJECT_DIR/.deployment-outputs.json" ]; then
        MI_CLIENT_ID=$(jq -r '.managedIdentityClientId' "$PROJECT_DIR/.deployment-outputs.json")
        PG_FQDN=$(jq -r '.postgresServerFqdn' "$PROJECT_DIR/.deployment-outputs.json")
        PG_DB=$(jq -r '.postgresDatabaseName' "$PROJECT_DIR/.deployment-outputs.json")
    else
        log_warn "No deployment outputs found. Some steps may fail."
    fi
fi

# Set AAD administrator on PostgreSQL (required for bootstrap)
if [ "$SKIP_INFRA" = false ]; then
    log_section "Setting PostgreSQL AAD Administrator"
    
    CURRENT_USER_ID=$(az ad signed-in-user show --query id -o tsv 2>/dev/null || echo "")
    CURRENT_USER_NAME=$(az ad signed-in-user show --query userPrincipalName -o tsv 2>/dev/null || echo "")
    
    if [ -n "$CURRENT_USER_ID" ] && [ -n "$CURRENT_USER_NAME" ]; then
        # Get server name from FQDN
        PG_SERVER_NAME=$(echo "$PG_FQDN" | cut -d'.' -f1)
        
        log_info "Setting $CURRENT_USER_NAME as AAD administrator..."
        az postgres flexible-server ad-admin create \
            --resource-group "$RESOURCE_GROUP" \
            --server-name "$PG_SERVER_NAME" \
            --display-name "$CURRENT_USER_NAME" \
            --object-id "$CURRENT_USER_ID" \
            --type User \
            --output none 2>/dev/null || log_warn "AAD admin may already be set"
        
        log_info "✅ AAD administrator configured"
    else
        log_warn "Could not get current user info. You may need to set AAD administrator manually."
    fi
fi

# Bootstrap PostgreSQL
if [ "$SKIP_BOOTSTRAP" = false ] && [ -n "${MI_CLIENT_ID:-}" ]; then
    log_section "Bootstrapping PostgreSQL"
    
    PG_SERVER_NAME=$(echo "$PG_FQDN" | cut -d'.' -f1)
    
    log_info "Running PostgreSQL bootstrap script..."
    "$SCRIPT_DIR/bootstrap-postgres.sh" \
        "$RESOURCE_GROUP" \
        "$PG_SERVER_NAME" \
        "$PG_DB" \
        "$MI_CLIENT_ID" || log_warn "Bootstrap may have failed. You can run it manually later."
else
    log_info "Skipping PostgreSQL bootstrap"
fi

# Deploy application
if [ "$SKIP_APP" = false ]; then
    log_section "Deploying Application"
    
    log_info "Building and deploying Node.js application..."
    
    # Get the container app name
    CONTAINER_APP_NAME="ca-${BASE_NAME}-${ENVIRONMENT}"
    
    # Deploy using az containerapp up (builds and deploys in one step)
    az containerapp up \
        --name "$CONTAINER_APP_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --source "$PROJECT_DIR/nodejs-example" \
        --output none
    
    log_info "✅ Application deployed"
else
    log_info "Skipping application deployment"
fi

# Final summary
log_section "Deployment Complete!"

if [ -n "${APP_FQDN:-}" ]; then
    echo ""
    log_info "🚀 Your application is available at:"
    log_info "   https://$APP_FQDN"
    echo ""
    log_info "API Endpoints:"
    log_info "   Health:     https://$APP_FQDN/health"
    log_info "   Info:       https://$APP_FQDN/api/info"
    log_info "   PostgreSQL: https://$APP_FQDN/api/postgres/test"
    log_info "   Storage:    https://$APP_FQDN/api/storage/sample-container"
    log_info "   Key Vault:  https://$APP_FQDN/api/keyvault"
fi

echo ""
log_info "Next steps:"
log_info "1. Test the PostgreSQL connection: curl https://$APP_FQDN/api/postgres/test"
log_info "2. Review the application logs in Azure Portal"
log_info "3. Check the /api/info endpoint for configuration details"
