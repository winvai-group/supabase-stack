#!/usr/bin/env bash
# ==============================================================================
# lib/superuser.sh - Remove superuser access from Studio & reassign DB objects
# ==============================================================================

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

enforce_remove_superuser() {
    log_step "Enforcing non-superuser access for Supabase Studio on ${TARGET_HOST}"

    # SQL script to reassign all public schema objects from supabase_admin to postgres
    local sql_script='
DO $$
DECLARE
    rec record;
    rel_count int := 0;
    fn_count int := 0;
    type_count int := 0;
BEGIN
    -- 1. Tables, views, sequences, materialized views, partitioned tables
    FOR rec IN
        SELECT c.relname, c.relkind
        FROM pg_class c
        WHERE c.relnamespace = '\''public'\''::regnamespace
        AND c.relowner = '\''supabase_admin'\''::regrole
        AND c.relkind IN ('\''r'\'', '\''v'\'', '\''S'\'', '\''m'\'', '\''p'\'')
        AND NOT EXISTS (
            SELECT 1 FROM pg_depend d
            WHERE d.classid = '\''pg_class'\''::regclass
            AND d.objid = c.oid
            AND d.deptype = '\''e'\''
        )
        ORDER BY CASE c.relkind
            WHEN '\''p'\'' THEN 0
            WHEN '\''m'\'' THEN 1
            WHEN '\''r'\'' THEN 2
            WHEN '\''v'\'' THEN 3
            WHEN '\''S'\'' THEN 4
        END
    LOOP
        EXECUTE format('\''ALTER %s public.%I OWNER TO postgres;'\'',
            CASE rec.relkind
                WHEN '\''r'\'' THEN '\''TABLE'\''
                WHEN '\''v'\'' THEN '\''VIEW'\''
                WHEN '\''m'\'' THEN '\''MATERIALIZED VIEW'\''
                WHEN '\''S'\'' THEN '\''SEQUENCE'\''
                WHEN '\''p'\'' THEN '\''TABLE'\''
            END,
            rec.relname
        );
        rel_count := rel_count + 1;
    END LOOP;

    -- 2. Functions and procedures
    FOR rec IN
        SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS args,
               CASE p.prokind WHEN '\''p'\'' THEN '\''PROCEDURE'\'' ELSE '\''FUNCTION'\'' END AS kind
        FROM pg_proc p
        WHERE p.pronamespace = '\''public'\''::regnamespace
        AND p.proowner = '\''supabase_admin'\''::regrole
        AND NOT EXISTS (
            SELECT 1 FROM pg_depend d
            WHERE d.classid = '\''pg_proc'\''::regclass
            AND d.objid = p.oid
            AND d.deptype = '\''e'\''
        )
    LOOP
        EXECUTE format('\''ALTER %s public.%I(%s) OWNER TO postgres;'\'',
            rec.kind, rec.proname, rec.args);
        fn_count := fn_count + 1;
    END LOOP;

    -- 3. Composite, enum, domain types
    FOR rec IN
        SELECT t.typname,
               CASE t.typtype WHEN '\''d'\'' THEN '\''DOMAIN'\'' ELSE '\''TYPE'\'' END AS kind
        FROM pg_type t
        WHERE t.typnamespace = '\''public'\''::regnamespace
        AND t.typowner = '\''supabase_admin'\''::regrole
        AND t.typtype IN ('\''c'\'', '\''e'\'', '\''d'\'')
        AND NOT EXISTS (
            SELECT 1 FROM pg_class c
            WHERE c.reltype = t.oid
            AND c.relkind IN ('\''r'\'', '\''v'\'', '\''S'\'', '\''m'\'', '\''p'\'')
        )
        AND NOT EXISTS (
            SELECT 1 FROM pg_depend d
            WHERE d.classid = '\''pg_type'\''::regclass
            AND d.objid = t.oid
            AND d.deptype = '\''e'\''
        )
    LOOP
        EXECUTE format('\''ALTER %s public.%I OWNER TO postgres;'\'',
            rec.kind, rec.typname);
        type_count := type_count + 1;
    END LOOP;

    RAISE NOTICE '\''Reassigned % relations, % routines, % types in public schema to postgres user'\'',
        rel_count, fn_count, type_count;
END $$;
'

    local exec_cmd="cd '${INSTALL_DIR}' && docker compose exec -T db psql -v ON_ERROR_STOP=1 -U supabase_admin -d postgres << 'SQL_EOF'
${sql_script}
SQL_EOF
"
    remote_exec "$exec_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"

    configure_studio_mcp_db_role

    log_info "Superuser permissions successfully removed from Studio; schema public reassigned to 'postgres'."
}

# Configure Studio MCP database credentials for read-only user
configure_studio_mcp_db_role() {
    log_step "Configuring Studio MCP server database credentials"
    local mcp_mode="${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}"
    local mcp_role_cmd
    if [[ "$mcp_mode" == "ssh-tunnel" ]]; then
        mcp_role_cmd="cd '${INSTALL_DIR}' && pg_pass=\$(grep '^POSTGRES_PASSWORD=' .env | cut -d= -f2-) && docker compose exec -T db psql -U supabase_admin -d postgres -c \"ALTER ROLE supabase_read_only_user WITH PASSWORD '\$pg_pass';\" 2>/dev/null || true"
    else
        mcp_role_cmd="cd '${INSTALL_DIR}' && docker compose exec -T db psql -U supabase_admin -d postgres -c \"ALTER ROLE supabase_read_only_user WITH PASSWORD NULL;\" 2>/dev/null || true"
    fi
    remote_exec "$mcp_role_cmd" "${DEFAULT_REMOTE_EXEC_TIMEOUT_SEC:-30}"
    log_info "Studio MCP credentials configured for mode '${mcp_mode}'."
}
