package com.example.diyconnector.config;

import com.azure.core.credential.AccessToken;
import com.azure.core.credential.TokenCredential;
import com.azure.core.credential.TokenRequestContext;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.Scheduled;

import javax.sql.DataSource;
import java.time.OffsetDateTime;
import java.util.concurrent.atomic.AtomicReference;

/**
 * PostgreSQL DataSource Configuration with Azure AD Token Authentication
 *
 * This configuration demonstrates the "token-as-password" pattern for connecting to
 * Azure Database for PostgreSQL Flexible Server using Entra ID (Azure AD) authentication.
 *
 * Key concepts:
 * 1. The database role must be named using the Application (Client) ID of the Managed Identity
 * 2. The token is used as the password
 * 3. Tokens expire (~1 hour) and must be refreshed before expiry
 *
 * CRITICAL: The username (DB_AAD_PRINCIPAL) must match the PostgreSQL role created with:
 * CREATE ROLE "<clientId>" WITH LOGIN IN ROLE azure_ad_user;
 */
@Configuration
@ConditionalOnProperty(name = "db.host")
public class PostgresDataSourceConfig {

    private static final Logger logger = LoggerFactory.getLogger(PostgresDataSourceConfig.class);

    /** Scope for Azure Database for PostgreSQL (Flexible Server) */
    private static final String POSTGRES_SCOPE = "https://ossrdbms-aad.database.windows.net/.default";

    /** Refresh tokens 5 minutes before expiry */
    private static final int TOKEN_REFRESH_BUFFER_SECONDS = 300;

    @Value("${db.host}")
    private String dbHost;

    @Value("${db.name:postgres}")
    private String dbName;

    @Value("${db.port:5432}")
    private int dbPort;

    @Value("${db.aad-principal}")
    private String dbAadPrincipal;

    @Value("${db.ssl.reject-unauthorized:true}")
    private boolean sslRejectUnauthorized;

    private final TokenCredential credential;
    private final AtomicReference<CachedToken> cachedToken = new AtomicReference<>();
    private HikariDataSource dataSource;

    public PostgresDataSourceConfig(TokenCredential credential) {
        this.credential = credential;
    }

    /**
     * Creates a HikariCP DataSource with Azure AD token authentication.
     */
    @Bean
    public DataSource dataSource() {
        logger.info("Initializing PostgreSQL DataSource with Azure AD authentication");
        logger.info("  Host: {}", dbHost);
        logger.info("  Database: {}", dbName);
        logger.info("  User (AAD Principal): {}", dbAadPrincipal);

        // Acquire initial token
        String token = getAccessToken();

        HikariConfig config = new HikariConfig();
        config.setJdbcUrl(String.format("jdbc:postgresql://%s:%d/%s", dbHost, dbPort, dbName));
        config.setUsername(dbAadPrincipal);
        config.setPassword(token);

        // SSL configuration
        if (sslRejectUnauthorized) {
            config.addDataSourceProperty("ssl", "true");
            config.addDataSourceProperty("sslmode", "require");
        }

        // Pool configuration
        config.setMaximumPoolSize(10);
        config.setMinimumIdle(2);
        config.setIdleTimeout(30000);
        config.setConnectionTimeout(10000);
        config.setMaxLifetime(1800000); // 30 minutes - less than token expiry

        // Connection test query
        config.setConnectionTestQuery("SELECT 1");

        this.dataSource = new HikariDataSource(config);
        return this.dataSource;
    }

    /**
     * Scheduled task to refresh the access token before it expires.
     * Runs every 45 minutes to ensure tokens are refreshed well before the ~1 hour expiry.
     */
    @Scheduled(fixedRate = 2700000) // 45 minutes
    public void refreshToken() {
        if (dataSource == null) {
            return;
        }

        try {
            logger.info("Refreshing PostgreSQL access token...");
            String newToken = getAccessToken();

            // Update the password in the pool configuration
            // HikariCP doesn't support dynamic password updates directly,
            // so we need to recreate connections with the new token
            dataSource.getHikariConfigMXBean().setPassword(newToken);

            // Soft evict idle connections so new ones use the new token
            dataSource.getHikariPoolMXBean().softEvictConnections();

            logger.info("PostgreSQL access token refreshed successfully");
        } catch (Exception e) {
            logger.error("Failed to refresh PostgreSQL access token", e);
        }
    }

    /**
     * Get an access token for PostgreSQL, using cache when possible.
     */
    private String getAccessToken() {
        CachedToken cached = cachedToken.get();
        OffsetDateTime now = OffsetDateTime.now();

        // Return cached token if still valid (with buffer)
        if (cached != null && cached.expiresOn.minusSeconds(TOKEN_REFRESH_BUFFER_SECONDS).isAfter(now)) {
            return cached.token;
        }

        // Acquire new token
        TokenRequestContext context = new TokenRequestContext().addScopes(POSTGRES_SCOPE);
        AccessToken accessToken = credential.getToken(context).block();

        if (accessToken == null) {
            throw new RuntimeException("Failed to acquire access token for PostgreSQL");
        }

        // Cache the new token
        CachedToken newCached = new CachedToken(accessToken.getToken(), accessToken.getExpiresAt());
        cachedToken.set(newCached);

        logger.info("Acquired new PostgreSQL access token, expires: {}", accessToken.getExpiresAt());

        return accessToken.getToken();
    }

    /**
     * Simple holder for cached token and expiry.
     */
    private record CachedToken(String token, OffsetDateTime expiresOn) {}
}
