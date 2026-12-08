#!/usr/bin/env bash
# ==============================================================================
# lib/cache_images.sh - Local Container Image Cache Manager (Dev Environment)
# ==============================================================================

# Include guard
if [[ -n "${_SUPA_CACHE_IMAGES_SH_LOADED:-}" ]]; then
    return 0
fi
_SUPA_CACHE_IMAGES_SH_LOADED=1

# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
# shellcheck source=lib/constants.sh
source "$(dirname "${BASH_SOURCE[0]}")/constants.sh"
# shellcheck source=lib/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
# shellcheck source=lib/ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/ssh.sh"

get_image_cache_dir() {
    local base_dir
    if [[ -n "${STACK_CACHE_DIR:-}" ]]; then
        base_dir="${STACK_CACHE_DIR}/images"
        ensure_dir "$base_dir" "${DIR_MODE_STD:-0755}"
        echo "$base_dir"
        return 0
    fi
    base_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/cache/images"
    ensure_dir "$base_dir" "${DIR_MODE_STD:-0755}"

    # If running in a git worktree and local cache is empty, check common repo dir
    if ! find "$base_dir" -maxdepth 1 -name "*.tar" -size +0c 2>/dev/null | grep -q .; then
        if command -v git >/dev/null 2>&1; then
            local common_git
            common_git=$(git rev-parse --git-common-dir 2>/dev/null || true)
            if [[ -n "$common_git" && -d "$(dirname "$common_git")/cache/images" ]]; then
                local fallback_dir
                fallback_dir="$(dirname "$common_git")/cache/images"
                if find "$fallback_dir" -maxdepth 1 -name "*.tar" -size +0c 2>/dev/null | grep -q .; then
                    echo "$fallback_dir"
                    return 0
                fi
            fi
        fi
    fi

    echo "$base_dir"
}

sanitize_image_name() {
    local image_name="$1"
    echo "$image_name" | tr '/:' '__'
}

# Resolve list of stack images from remote target or local compose layer
get_stack_images() {
    local images=""
    if [[ -n "${TARGET_HOST:-}" ]]; then
        images=$(remote_exec "cd '${INSTALL_DIR}' && docker compose config --images 2>/dev/null" "${DEFAULT_COMMAND_TIMEOUT_SEC:-20}" || true)
    fi

    if [[ -z "$images" ]]; then
        # Fallback to local compose resolution if remote is offline
        local compose_dir overlays_dir
        compose_dir="$(resolve_local_vendor_dir)"
        overlays_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/overlays"
        if [[ -d "$compose_dir" && -f "${compose_dir}/docker-compose.yml" ]]; then
            local compose_list
            compose_list="$(build_compose_file_list "$compose_dir" "${COMPOSE_OVERRIDES-logs:nginx}" "${TARGET_MCP_MODE:-${DEFAULT_MCP_MODE}}")"
            local -a compose_args=()
            local -a cf_entries=()
            IFS=':' read -ra cf_entries <<<"$compose_list"
            local cf
            for cf in "${cf_entries[@]}"; do
                if [[ "$cf" == "docker-compose.custom.yml" || "$cf" == "docker-compose.mcp.yml" ]]; then
                    compose_args+=(-f "${overlays_dir}/${cf}")
                else
                    compose_args+=(-f "${compose_dir}/${cf}")
                fi
            done
            local -a env_file_args=()
            if [[ ! -f "${compose_dir}/.env" && -f "${compose_dir}/.env.example" ]]; then
                env_file_args=(--env-file "${compose_dir}/.env.example")
            fi
            images=$(cd "$compose_dir" && docker compose "${env_file_args[@]}" "${compose_args[@]}" config --images 2>/dev/null || true)
        fi
    fi

    if [[ -z "$images" ]]; then
        log_warn "Could not determine stack images from compose files."
        return 1
    fi

    echo "$images" | tr ' ' '\n' | grep -v '^$' | sort -u
}

# Ensure all required stack images are present on target host (sequential, resilient pulls with retries)
ensure_stack_images_ready() {
    local force_pull="${1:-0}"
    log_step "Verifying container images on ${TARGET_HOST}"

    local images
    if ! images=$(get_stack_images); then
        log_error "Could not retrieve stack images list."
        return 1
    fi

    local total=0
    for img in $images; do
        [ -n "$img" ] && total=$((total + 1))
    done

    local current=0
    local pulled=0
    local present=0
    local max_retries="${IMAGE_PULL_RETRIES:-${DEFAULT_IMAGE_PULL_RETRIES:-5}}"
    local pull_timeout="${IMAGE_PULL_TIMEOUT_SEC:-${DEFAULT_IMAGE_PULL_TIMEOUT_SEC:-1800}}"

    for img in $images; do
        [ -z "$img" ] && continue
        current=$((current + 1))

        # Check if already present on target host
        if [[ "$force_pull" != "1" ]]; then
            if remote_exec "docker image inspect '${img}' >/dev/null 2>&1" "${DEFAULT_COMMAND_TIMEOUT_SEC:-20}"; then
                log_info "[${current}/${total}] Image already present: ${img}"
                present=$((present + 1))
                continue
            fi
        fi

        log_step "[${current}/${total}] Pulling missing image: ${img}"
        local success=0
        for attempt in $(seq 1 "$max_retries"); do
            log_info "Downloading ${img} (attempt ${attempt}/${max_retries}, timeout: ${pull_timeout}s)..."
            if remote_exec_live "docker pull '${img}'" "$pull_timeout"; then
                success=1
                pulled=$((pulled + 1))
                break
            fi
            log_warn "Failed to pull ${img} on attempt ${attempt}/${max_retries}."
            if [[ "$attempt" -lt "$max_retries" ]]; then
                log_info "Retrying in 5 seconds..."
                sleep 5
            fi
        done

        if [[ "$success" -ne 1 ]]; then
            die "Failed to download image ${img} after ${max_retries} attempts on ${TARGET_HOST}. Check internet connection / Docker Hub availability."
        fi
    done

    log_success "All ${total} container images verified and ready on ${TARGET_HOST} (${present} present, ${pulled} pulled)."
    return 0
}

# Save stack images from target host to local cache directory via streaming SSH
save_image_cache() {
    local force="${1:-0}"
    local cache_dir
    cache_dir="$(get_image_cache_dir)"

    log_step "Exporting container images from ${TARGET_HOST} to local cache (${cache_dir})"

    local images
    if ! images=$(get_stack_images); then
        log_error "Failed to retrieve stack image list."
        return 1
    fi

    local manifest="${cache_dir}/manifest.txt"
    local total=0
    local cached=0
    local saved=0

    for img in $images; do
        [ -z "$img" ] && continue
        total=$((total + 1))
        local safe_name
        safe_name=$(sanitize_image_name "$img")
        local tar_path="${cache_dir}/${safe_name}.tar"

        if [[ -f "$tar_path" && -s "$tar_path" && "$force" != "1" ]]; then
            log_info "Already cached: ${img} -> ${safe_name}.tar"
            cached=$((cached + 1))
            continue
        fi

        log_step "Streaming image from ${TARGET_HOST}: ${img} -> ${safe_name}.tar"
        local stream_timeout="${DEFAULT_IMAGE_STREAM_TIMEOUT_SEC:-600}"
        local exit_code=0
        remote_stream_out "docker save '${img}'" "$stream_timeout" >"$tar_path" || exit_code=$?

        if [[ $exit_code -ne 0 || ! -s "$tar_path" ]]; then
            rm -f "$tar_path"
            log_warn "Failed to save image ${img} (exit code: $exit_code)."
        else
            local size
            size=$(du -h "$tar_path" 2>/dev/null | awk '{print $1}')
            log_info "Saved ${img} (${size})"
            saved=$((saved + 1))
        fi
    done

    # Generate manifest
    {
        echo "# Supabase Stack Image Cache Manifest"
        echo "# Generated: $(date -u '+%Y-%m-%d %H:%M:%SZ')"
        for f in "${cache_dir}"/*.tar; do
            [ -f "$f" ] || continue
            local fn
            fn=$(basename "$f")
            local sz
            sz=$(du -h "$f" 2>/dev/null | awk '{print $1}')
            printf "%-50s %s\n" "$fn" "$sz"
        done
    } >"$manifest"

    log_info "Image cache complete: ${saved} saved, ${cached} existing, total: ${total}."
    return 0
}

# Load cached images into target host over SSH
load_image_cache() {
    local cache_dir
    cache_dir="$(get_image_cache_dir)"

    local tars
    tars=$(find "$cache_dir" -maxdepth 1 -name "*.tar" -size +0c 2>/dev/null || true)
    if [[ -z "$tars" ]]; then
        log_info "No cached image archives found in ${cache_dir}."
        return 1
    fi

    log_step "Loading cached container images onto ${TARGET_HOST}"

    # Get list of existing images on target
    local existing_images
    existing_images=$(remote_exec "docker images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null" "${DEFAULT_COMMAND_TIMEOUT_SEC:-20}" || true)

    local loaded=0
    local skipped=0

    for tar_file in $tars; do
        local safe_name
        safe_name=$(basename "$tar_file" .tar)

        # Check if already on target
        local is_present=0
        for existing in $existing_images; do
            local existing_safe
            existing_safe=$(sanitize_image_name "$existing")
            if [[ "$existing_safe" == "$safe_name" ]]; then
                is_present=1
                break
            fi
        done

        if [[ "$is_present" -eq 1 ]]; then
            log_info "Image already present on ${TARGET_HOST}: ${safe_name}"
            skipped=$((skipped + 1))
            continue
        fi

        log_step "Streaming cached image to ${TARGET_HOST}: $(basename "$tar_file")"
        local stream_timeout="${DEFAULT_IMAGE_STREAM_TIMEOUT_SEC:-600}"
        local exit_code=0
        remote_stream_in "docker load" "$stream_timeout" <"$tar_file" || exit_code=$?

        if [[ $exit_code -eq 0 ]]; then
            loaded=$((loaded + 1))
        else
            log_warn "Failed to load ${tar_file} onto ${TARGET_HOST}."
        fi
    done

    log_info "Image load complete: ${loaded} loaded, ${skipped} skipped."
    return 0
}

# Pull latest images from registries and update local cache
update_image_cache() {
    log_step "Updating container images from registries and refreshing cache for ${TARGET_HOST}"

    # Pull fresh images on target host using resilient sequential puller
    ensure_stack_images_ready 1

    # Export updated images to local cache with force flag
    save_image_cache 1
}

# Display image cache status and manifest
show_image_cache_status() {
    local cache_dir
    cache_dir="$(get_image_cache_dir)"

    echo ""
    echo "================================================================================"
    echo "                      Container Image Cache Status"
    echo "================================================================================"
    echo "Cache Directory: ${cache_dir}"

    local manifest="${cache_dir}/manifest.txt"
    if [[ -f "$manifest" ]]; then
        echo ""
        cat "$manifest"
    else
        local tars
        tars=$(find "$cache_dir" -maxdepth 1 -name "*.tar" 2>/dev/null || true)
        if [[ -z "$tars" ]]; then
            echo "Status:          EMPTY (No container images cached yet)"
        else
            echo "Cached Archives:"
            find "$cache_dir" -maxdepth 1 -name "*.tar" -exec du -h {} + 2>/dev/null | awk '{printf "  %-50s %s\n", $2, $1}'
        fi
    fi

    local total_size
    total_size=$(du -sh "$cache_dir" 2>/dev/null | awk '{print $1}')
    echo ""
    echo "Total Cache Size: ${total_size}"
    echo "================================================================================"
    echo ""
}
