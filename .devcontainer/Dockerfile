FROM mcr.microsoft.com/devcontainers/base:ubuntu

# Install PostgreSQL client for database operations
RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get -y install --no-install-recommends \
    postgresql-client \
    jq \
    curl \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Set up shell customization
RUN echo 'alias ll="ls -la"' >> /home/vscode/.bashrc \
    && echo 'export PS1="\[\e[32m\]\u@diy-connector\[\e[0m\]:\[\e[34m\]\w\[\e[0m\]$ "' >> /home/vscode/.bashrc

# Create workspace directory
WORKDIR /workspaces

USER vscode
