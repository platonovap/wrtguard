#!/usr/bin/env bash
set -euo pipefail

# Использование:
#   ./scripts/setup_skills.sh
#   ./scripts/setup_skills.sh --agent gemini-cli
#   WITH_NFT_NICHE=1 ./scripts/setup_skills.sh

EXTRA_ARGS=("$@")

if ! command -v npx >/dev/null 2>&1; then
  echo "Ошибка: требуется Node.js / npx для установки скиллов с skills.sh" >&2
  exit 1
fi

install_skill() {
  local repo="$1"
  local skill="$2"
  echo "==> Установка скилла '${skill}' из ${repo}..."
  npx --yes skills add "https://github.com/${repo}" --skill "${skill}" -y "${EXTRA_ARGS[@]}"
}

echo "=== Установка профильных скиллов для wrtguard (OpenWrt) ==="

# Shell / Linux / Firewall (sickn33/agentic-awesome-skills, ~51.4k stars)
install_skill "sickn33/agentic-awesome-skills" "firewall-config"
install_skill "sickn33/agentic-awesome-skills" "linux-shell-scripting"

# Defensive Bash, ShellCheck, API, CI/CD (wshobson/agents, ~43.5k stars)
install_skill "wshobson/agents" "bash-defensive-patterns"
install_skill "wshobson/agents" "shellcheck-configuration"
install_skill "wshobson/agents" "api-design-principles"
install_skill "wshobson/agents" "github-actions-templates"

# Безопасность CI/CD (github/awesome-copilot, ~42k stars)
install_skill "github/awesome-copilot" "github-actions-hardening"

# Опциональный узкопрофильный скилл для ревью правил nftables
if [[ "${WITH_NFT_NICHE:-0}" == "1" ]]; then
  install_skill "tttpob/skills" "nftables-rule-writing"
fi

echo "=== Готово: скиллы для wrtguard установлены ==="