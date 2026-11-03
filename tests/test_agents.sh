#!/usr/bin/env bash
# ==============================================================================
# tests/test_agents.sh - Validate Antigravity Customization Catalog & Docs
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "=== Running Antigravity Catalog & Structure Tests ==="

# 1. Verify AGENTS.md existence
echo -n "Test 1: AGENTS.md existence... "
if [[ -f "${ROOT_DIR}/AGENTS.md" && -f "${ROOT_DIR}/.agents/AGENTS.md" ]]; then
    echo "PASS"
else
    echo "FAIL (AGENTS.md or .agents/AGENTS.md missing)"
    exit 1
fi

# 2. Verify rules frontmatter & size limit (< 24 KB)
echo -n "Test 2: Rules YAML frontmatter & 24KB limit... "
for rule in "${ROOT_DIR}/.agents/rules/"*.md; do
    size=$(stat -c%s "$rule")
    if [[ $size -gt 24000 ]]; then
        echo "FAIL (Rule $rule exceeds 24KB limit: $size bytes)"
        exit 1
    fi
    if ! grep -q "^trigger: " "$rule" || ! grep -q "^description: " "$rule"; then
        echo "FAIL (Rule $rule missing trigger or description in frontmatter)"
        exit 1
    fi
done
echo "PASS"

# 3. Verify skills frontmatter
echo -n "Test 3: Skills SKILL.md YAML frontmatter... "
for skill_dir in "${ROOT_DIR}/.agents/skills/"*/; do
    skill_file="${skill_dir}SKILL.md"
    if [[ ! -f "$skill_file" ]]; then
        echo "FAIL (Missing SKILL.md in $skill_dir)"
        exit 1
    fi
    if ! grep -q "^name: " "$skill_file" || ! grep -q "^description: " "$skill_file"; then
        echo "FAIL (Missing name or description in $skill_file)"
        exit 1
    fi
done
echo "PASS"

# 4. Verify custom agents frontmatter
echo -n "Test 4: Agents YAML frontmatter... "
for agent in "${ROOT_DIR}/.agents/agents/"*.md; do
    if ! grep -q "^name: " "$agent" || ! grep -q "^description: " "$agent"; then
        echo "FAIL (Agent $agent missing name or description)"
        exit 1
    fi
done
echo "PASS"

# 5. Verify JSON configurations
echo -n "Test 5: JSON configuration validity... "
python3 -c "import json; json.load(open('${ROOT_DIR}/.agents/hooks.json'))"
python3 -c "import json; json.load(open('${ROOT_DIR}/.agents/mcp_config.json'))"
python3 -c "import json; json.load(open('${ROOT_DIR}/.agents/plugins/supabase-stack-ops/plugin.json'))"
echo "PASS"

# 6. Verify docs structure
echo -n "Test 6: Documentation catalog & removed legacy prompts... "
if [[ ! -f "${ROOT_DIR}/docs/prompt.md" && \
      ! -f "${ROOT_DIR}/docs/prompt_ru.md" && \
      -f "${ROOT_DIR}/docs/architecture.md" && \
      -f "${ROOT_DIR}/docs/production-guide.md" && \
      -f "${ROOT_DIR}/docs/README.md" && \
      ! -f "${ROOT_DIR}/prompt.md" && \
      ! -f "${ROOT_DIR}/prompt_ru.md" ]]; then
    echo "PASS"
else
    echo "FAIL (Documentation files missing or deprecated prompt files still present)"
    exit 1
fi

echo "All Antigravity catalog & structure tests passed successfully!"
