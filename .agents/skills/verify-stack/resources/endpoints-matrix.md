# Supabase Service Endpoints & Verification Matrix

| Service | Public Endpoint Path | Internal Container Port | Expected HTTP Status / Response |
| :--- | :--- | :--- | :--- |
| **Nginx Edge Proxy** | `https://<domain>/` | 80, 443 | 200 OK / 302 Redirect |
| **Supabase Studio** | `https://<domain>/` | 3000 | 200 OK (HTML UI) |
| **Envoy API Gateway** (`supabase-envoy`) | `https://<domain>/` | 8000 (HTTP), 8443 (HTTPS) | Reverse proxy for REST/Auth/Storage |
| **PostgREST** | `https://<domain>/rest/v1/` | 3001 (`DEFAULT_REST_PORT`) | 200 OK / OpenAPI schema |
| **GoTrue (Auth)** | `https://<domain>/auth/v1/health` | 9999 | 200 OK (`{"version": "..."}`) |
| **Storage (S3)** | `https://<domain>/storage/v1/s3` | 5000 | 403 Forbidden / 200 OK (SigV4) |
| **Realtime** | `https://<domain>/realtime/v1/` | 4001 host / 4000 container | 200 OK / Websocket upgrade |
| **Logflare** | Internal | 4000 | Metrics & log ingestion |
| **Vector** | Internal | 9001 | Syslog / Docker log forwarder |
| **Email Templates** | `http://nginx:8088/email-templates/` | 8088 | 200 OK (HTML templates) |
| **Studio MCP** | `http://127.0.0.1:8000/mcp` (SSH tunnel) | 8000 | `POST` JSON-RPC 200 OK via tunnel (WAN: 403 Forbidden) |
