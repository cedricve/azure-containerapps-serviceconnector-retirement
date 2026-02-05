package com.example.diyconnector.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.autoconfigure.condition.ConditionalOnBean;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

import javax.sql.DataSource;
import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Map;

/**
 * PostgreSQL Service with Managed Identity Authentication
 *
 * This service demonstrates the "token-as-password" pattern for connecting to
 * Azure Database for PostgreSQL Flexible Server using Entra ID authentication.
 *
 * The actual token acquisition and refresh is handled by PostgresDataSourceConfig.
 */
@Service
@ConditionalOnBean(DataSource.class)
public class PostgresService {

    private static final Logger logger = LoggerFactory.getLogger(PostgresService.class);

    private final JdbcTemplate jdbcTemplate;

    public PostgresService(DataSource dataSource) {
        this.jdbcTemplate = new JdbcTemplate(dataSource);
        logger.info("PostgreSQL service initialized");
    }

    /**
     * Test the database connection by executing a simple query.
     */
    public Map<String, Object> testConnection() {
        Map<String, Object> result = new HashMap<>();

        try {
            OffsetDateTime serverTime = jdbcTemplate.queryForObject(
                "SELECT NOW()", OffsetDateTime.class);

            result.put("success", true);
            result.put("serverTime", serverTime);
            result.put("message", "Successfully connected to PostgreSQL with Managed Identity");
        } catch (Exception e) {
            logger.error("PostgreSQL connection test failed", e);
            result.put("success", false);
            result.put("error", e.getMessage());
        }

        return result;
    }

    /**
     * Get database version and connection info.
     */
    public Map<String, Object> getDatabaseInfo() {
        Map<String, Object> info = new HashMap<>();

        try {
            String version = jdbcTemplate.queryForObject("SELECT version()", String.class);
            String currentUser = jdbcTemplate.queryForObject("SELECT current_user", String.class);
            String currentDatabase = jdbcTemplate.queryForObject("SELECT current_database()", String.class);

            info.put("version", version);
            info.put("currentUser", currentUser);
            info.put("currentDatabase", currentDatabase);
            info.put("success", true);
        } catch (Exception e) {
            logger.error("Failed to get database info", e);
            info.put("success", false);
            info.put("error", e.getMessage());
        }

        return info;
    }

    /**
     * Execute a custom query (for demo purposes - don't expose in production!).
     */
    public Map<String, Object> executeQuery(String sql) {
        Map<String, Object> result = new HashMap<>();

        try {
            var rows = jdbcTemplate.queryForList(sql);
            result.put("success", true);
            result.put("rowCount", rows.size());
            result.put("rows", rows);
        } catch (Exception e) {
            logger.error("Query execution failed", e);
            result.put("success", false);
            result.put("error", e.getMessage());
        }

        return result;
    }

    /**
     * Health check - verify the connection is working.
     */
    public boolean healthCheck() {
        try {
            jdbcTemplate.queryForObject("SELECT 1", Integer.class);
            return true;
        } catch (Exception e) {
            logger.warn("PostgreSQL health check failed", e);
            return false;
        }
    }
}
