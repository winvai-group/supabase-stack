# Supabase Stack - Сервис развёртывания и управления Self-Hosted Supabase

Готовый к промышленной эксплуатации модульный сервис для развёртывания и полного жизненного цикла Supabase на собственных серверах: локально (виртуальная или выделенная машина Linux), в облачном VPS (Stage), а также на Production-окружении.

---

## Оглавление
1. [Обзор проекта](#1-обзор-проекта)
2. [Архитектура и ключевые особенности](#2-архитектура-и-ключевые-особенности)
3. [Структура репозитория](#3-структура-репозитория)
4. [Поддерживаемые операционные системы и требования](#4-поддерживаемые-операционные-системы-и-требования)
5. [Единая конфигурация (config/supabase-stack.conf)](#5-единая-конфигурация-configsupabase-stackconf)
6. [Централизованный Jump-хост / Bastion Gateway](#6-централизованный-jump-хост--bastion-gateway)
7. [Автоматическое безопасное обновление SSH known_hosts](#7-автоматическое-безопасное-обновление-ssh-known_hosts)
8. [Справочник команд CLI и всех рабочих флагов](#8-справочник-команд-cli-и-всех-рабочих-флагов)
9. [Маскирование секретов в терминале (Zero Terminal Secret Exposure)](#9-маскирование-секретов-в-терминале-zero-terminal-secret-exposure)
10. [Доступ к Supabase Studio из браузера Windows 11](#10-доступ-к-supabase-studio-из-браузера-windows-11)
11. [Получение логина и пароля Studio](#11-получение-логина-и-пароля-studio)
12. [Подготовка и автономное развёртывание на все машины](#12-подготовка-и-автономное-развёртывание-на-все-машины)
    - [Автономные топологии развёртывания](#автономные-топологии-развёртывания)
    - [Шаг 1: Конфигурация (`config/supabase-stack.conf`)](#шаг-1-конфигурация-configsupabase-stackconf)
    - [Шаг 2: Предварительная проверка внешних зеркал](#шаг-2-предварительная-проверка-внешних-зеркал)
    - [Шаг 3: Проверка доступности и очистка known_hosts](#шаг-3-проверка-доступности-и-очистка-known_hosts)
    - [Шаг 4: Развёртывание стека Supabase и периметра Docker (Dev, Stage, Prod)](#шаг-4-развёртывание-стека-supabase-и-периметра-docker-dev-stage-prod)
    - [Шаг 5: Проверка периметра и сквозное тестирование](#шаг-5-проверка-периметра-и-сквозное-тестирование)
13. [Безопасность: удаление прав суперпользователя](#13-безопасность-удаление-прав-суперпользователя)
14. [Кастомные шаблоны email](#14-кастомные-шаблоны-email)
15. [Протокол S3 (S3 Gateway, SigV4)](#15-протокол-s3-s3-gateway-sigv4)
16. [Локальное кэширование и оптимизация производительности](#16-локальное-кэширование-и-оптимизация-производительности)
17. [Английская версия](#17-английская-версия)

---

## 1. Обзор проекта

Supabase Stack — это на 100% самостоятельный, автономный и воспроизводимый движок развёртывания self-hosted Supabase на базе официальных Docker-компонентов. Проект строго соблюдает **неизменяемость вендорных исходников** (`supabase-master/docker/*`) и предоставляет декларативное управление жизненным циклом со встроенной изоляцией периметра контейнеров Docker (`DOCKER-USER`) и нейтральной к хосту проверкой портов (`lib/port_guard.sh`).

### Полностью автономная архитектура
`supabase-stack` надёжно разворачивается на любом стандартном сервере Linux (чистом или предварительно настроенном) без каких-либо зависимостей от сторонних проектов:
- **Автономная оркестрация контейнеров**: Автоматическая установка Docker Engine и Compose, настройка зеркал реестра, приоритет IPv4, маскирование секретов, SSL (Local CA / Let's Encrypt), кастомные шаблоны писем, Studio без прав суперпользователя и режимы безопасности MCP.
- **Нейтральная к файрволу хоста изоляция `DOCKER-USER`**: Защита опубликованных портов контейнеров (`5432`, `6543`, `8000`) от внешнего доступа из WAN без изменения `INPUT`, UFW, firewalld, SSH или fail2ban.
- **Предварительная проверка конфликтов портов (`lib/port_guard.sh`)**: Проверка доступности `HTTP_PORT` и `HTTPS_PORT` перед `docker compose up`, прерывание с диагностикой PID по умолчанию (`PORT_CONFLICT_POLICY="fail"`) или опциональное освобождение портов от системного `nginx.service` (`PORT_CONFLICT_POLICY="stop-host-nginx"`).

### Поддерживаемые окружения
| Окружение | Инфраструктура | Политика доменов | Сертификаты TLS / SSL | API Gateway |
|:---|:---|:---|:---|:---|
| **dev** | Локальная машина / VM | Из `supabase-stack.conf` (напр. `<DEV_DOMAIN>`) | Самоподписанный / Local CA (OpenSSL SAN) | Envoy через Nginx (443) |
| **stage** | Облачный VPS (Staging) | Из `supabase-stack.conf` (напр. `<STAGE_DOMAIN>`) | Let's Encrypt (ACME HTTP-01) | Envoy через Nginx (443) |
| **prod** | Облачный VPS (Production) | Из `supabase-stack.conf` (напр. `<PROD_DOMAIN>`) | Let's Encrypt (ACME HTTP-01) | Envoy через Nginx (443) |

---

## 2. Архитектура и ключевые особенности

- **Неизменяемость исходников Supabase**: Все файлы в `supabase-master/docker/*` остаются строго read-only. Любые кастомизации накладываются через оверлеи Docker Compose (`COMPOSE_FILE`) и скрипты проекта.
- **Маскирование секретов в реальном времени**: При развёртывании (`setup`) и генерации ключей все пароли, токены JWT и API-ключи автоматически перехватываются потоковым фильтром и маскируются в выводе терминала (`**************** [MASKED]`).
- **Полная поддержка всех рабочих флагов**: CLI-оркестратор поддерживает флаги оригинальных вендорных скриптов (`run.sh`, `setup.sh`, `update.sh`, `reset.sh`, `utils/*.sh`), а также специализированные флаги изоляции периметра Docker, кэширования, Jump-хоста и интеграции с Windows 11.
- **Автономная изоляция периметра Docker (`DOCKER-USER`)**:
  - При публикации портов контейнеров (PostgreSQL `5432`, Supavisor `6543`, Kong/Envoy `8000`) Docker создаёт правила `PREROUTING`, которые обходят файрвол хоста (UFW/firewalld).
  - Модуль `lib/docker_perimeter.sh` автономно включает `net.ipv4.ip_forward=1`, настраивает цепочку `DOCKER-USER` (разрешая `ESTABLISHED,RELATED`, `127.0.0.1/32`, подсети RFC1918 и порты `HTTP_PORT`/`HTTPS_PORT` из WAN) и сбрасывает весь остальной внешний трафик (`-j DROP`) через нейтральный к хостовым файрволам systemd-сервис `supabase-docker-perimeter.service` (`/usr/local/sbin/supabase-docker-perimeter.sh`) — не затрагивая `INPUT`/`OUTPUT`, SSH, fail2ban, UFW, firewalld и не устанавливая конфликтующие с `ufw` пакеты.
- **Усиленная защита файлов, асимметричная аутентификация и контроль переключателей**:
  - Строгие права `0600` на `.env`, `.env.bak.*` и приватные ключи TLS (`privkey.pem`, `local-ca.key`), удаление остаточных `.old`-файлов, атомарное обновление `.env` через Python 3 (безопасное для спецсимволов), сохранение асимметричных переменных ES256/JWKS и шаблонов писем в `overlays/docker-compose.custom.yml`, а также строгая обработка `STACK_COMPOSE_OVERRIDES`, `STACK_ENABLE_CUSTOM_EMAIL`, `STACK_ENABLE_S3_PROTOCOL` и валидация `CERTBOT_EMAIL`.
- **Кэширование сертификатов Let's Encrypt (Stage & Prod)**: Автоматическое сохранение сертификатов, учетных записей ACME и параметров DH в локальном каталоге `cache/certs/` (в `.gitignore`). Предотвращает исчерпание лимитов Let's Encrypt при повторных развёртываниях.
- **Кэширование образов контейнеров (Dev)**: Потоковая передача архивов образов (`cache/images/*.tar`) через SSH для ускорения тестирования чистых установок без повторной загрузки из интернета.
- **Интеграция со Studio из Windows 11**: Утилиты для автоматического обновления `hosts` (`C:\Windows\System32\drivers\etc\hosts`) с созданием резервных копий и экспорт корневого сертификата Dev Root CA для браузеров.
- **Управление учетными данными Studio**: Команда и флаг `-s, --studio-credentials` для мгновенного получения URL, логина и пароля Studio.
- **Единый конфигурационный файл**: Все параметры окружений, IP-адреса, домены, SSH-порты, политики портов прокси и настройки SMTP задаются в `config/supabase-stack.conf`.
- **Полная наблюдаемость (Observability)**: Встроенная аналитика Logflare, сборщик логов Vector и Supabase Studio Logs Explorer.
- **Безопасность без суперпользователя**: Снятие прав суперпользователя со Studio/Meta и перенос объектов схемы `public` на роль `postgres`.
- **Кастомные шаблоны email**: Адаптивные HTML-шаблоны для подтверждения почты, восстановления пароля, входа по волшебной ссылке и приглашений.
- **Интеграция S3**: Полноценный эндпоинт `/storage/v1/s3` с поддержкой ключей SigV4 и совместимостью с AWS CLI и SDK.
- **Защищённый Model Context Protocol (MCP)**: Официальная self-hosting архитектура Supabase с нулевой внешней экспозицией (Envoy RBAC блокирует WAN по умолчанию), привязкой к loopback, управлением зашифрованным SSH-туннелем (`bin/supabase-stack mcp-tunnel`) и генератором клиентских конфигураций для AI-ассистентов (Antigravity, Cursor, Claude Desktop).
- **Автоматизированная синхронизация документации**: Непрерывное соответствие между изменениями в кодовой базе и двуязычной документацией (`README.md` и `README_RU.md`), контролируемое pre-commit хуками git и автоматизированным аудитором (`.agents/scripts/check-readme-sync.sh`).

---

## 3. Структура репозитория

```text
supabase-stack/
├── bin/
│   └── supabase-stack            # Главный исполняемый оркестратор CLI
├── lib/
│   ├── common.sh                 # Общие функции, логгер, бэкапы с миллисекундами, таймауты
│   ├── constants.sh              # Единый реестр портов, таймаутов, URL и системных лимитов
│   ├── config.sh                 # Парсер конфигурации и переключатель профилей окружений
│   ├── cli.sh                    # Парсер командной строки CLI и диспетчер команд
│   ├── known_hosts.sh            # Точечная безопасная очистка known_hosts и ssh-keyscan
│   ├── ssh.sh                    # Фасадная обертка SSH/SCP
│   ├── ssh_auth.sh               # Аутентификация SSH, ключи и обработчик askpass
│   ├── ssh_transport.sh          # Транспортный уровень SSH/SCP, повторы и запуск команд
│   ├── docker.sh                 # Диспетчер Docker Compose и команд run.sh
│   ├── docker_perimeter.sh       # Автономная изоляция периметра контейнеров DOCKER-USER
│   ├── ssl.sh                    # Генератор сертификатов OpenSSL SAN и управление Let's Encrypt
│   ├── templates.sh              # Развертывание HTML-шаблонов писем и настройка GoTrue
│   ├── superuser.sh              # Лишение Studio прав суперпользователя и перенос схемы public
│   ├── mask.sh                   # Фильтр потока для маскирования секретов и паролей в консоли
│   ├── mcp.sh                    # Политики RBAC, статус и конфиги клиентов Model Context Protocol
│   ├── mcp_envoy.sh              # Общий локатор маршрутов Envoy MCP, билдеры RBAC и статуса
│   ├── mcp_tunnel.sh             # Управление защищёнными SSH-туннелями к Studio MCP
│   ├── port_guard.sh             # Предварительная проверка конфликтов портов и политика прокси
│   ├── upstream.sh               # Диспетчер оригинальных скриптов Docker и их флагов
│   ├── studio.sh                 # Извлечение учетных данных Studio и настройка доступа Windows 11
│   ├── deploy.sh                 # Синхронизация проекта, генерация .env и запуск стека
│   ├── deploy_prep.sh            # Проверка ОС, установка Docker Engine и системных зависимостей
│   ├── verify.sh                 # Сквозное автоматизированное тестирование сервисов и периметра
│   ├── hosts.sh                  # Помощник настройки /etc/hosts и hosts в Windows 11
│   ├── cache_certs.sh            # Управление локальным кэшем сертификатов SSL (Stage и Prod)
│   ├── cache_images.sh           # Управление локальным кэшем образов контейнеров (Dev)
│   └── preflight.sh              # Проверка внешних зеркал и сетевой доступности
├── .githooks/                    # Точка совместимости для pre-commit хука
│   └── pre-commit                # Делегирует в .agents/hooks/git-hooks/pre-commit
├── .github/                      # Управление GitHub, шаблоны и CI/CD
│   ├── CODEOWNERS                # Валидированные владельцы (< 3 MB, @winvai-group)
│   ├── dependabot.yml            # Еженедельные обновления github-actions и pre-commit
│   ├── PULL_REQUEST_TEMPLATE.md  # Чек-лист Pull Request
│   ├── ISSUE_TEMPLATE/           # Структурированные формы багов/фич и security-ссылка
│   └── workflows/
│       ├── ci.yml                # Линтинг, zizmor, аудиты, dep-review, тесты, split SARIF
│       ├── codeql.yml            # Расширенный CodeQL (actions, split SARIF)
│       ├── release.yml           # Подписанные теги v*, SBOM, аттестации, immutable release
│       └── pin-monitor.yml       # Еженедельный мониторинг CLI-пинов вне Dependabot
├── governance/                   # Декларативные манифесты GitHub Free (Public)
│   ├── ruleset-develop.json      # Правила ветки develop (squash, подписи, проверки)
│   ├── ruleset-stage.json        # Правила ветки stage (merge, подписи, проверки)
│   ├── ruleset-main.json         # Правила ветки main (merge, подписи, проверки)
│   ├── ruleset-tags.json         # Правила тегов refs/tags/v* (подписи, неизменяемость)
│   ├── environment-release.json  # Среда release (wait_timer: 15, политика тегов)
│   ├── deployment-policy-tags.json # Политика развёртывания: теги v*
│   ├── actions-selected-allowlist.json # Список разрешённых сторонних Actions
│   └── apply-governance.sh       # Идемпотентный скрипт gh api (dry-run по умолчанию)
├── AGENTS.md                     # Операционные стандарты и инварианты агентов Antigravity
├── .agents/                      # Каталог кастомизаций Antigravity
│   ├── AGENTS.md                 # Правила каталога кастомизаций
│   ├── rules/                    # Модульные правила-ограничения
│   │   ├── upstream-invariance.md
│   │   ├── zero-hardcoded-config.md
│   │   ├── anti-hang-timeouts.md
│   │   ├── backup-invariant.md
│   │   ├── modular-architecture.md
│   │   ├── secret-masking.md
│   │   ├── network-routing.md
│   │   ├── studio-security.md
│   │   ├── mcp-security.md
│   │   ├── readme-sync-invariant.md
│   │   ├── multi-distro-support.md
│   │   ├── tri-branch-workflow.md
│   │   ├── github-readiness.md
│   │   ├── semver-and-tagging.md
│   │   ├── agents-evolution.md
│   │   └── lifecycle-hooks-safety.md
│   ├── skills/                   # Повторно используемые рабочие процессы (скиллы)
│   │   ├── deploy-environment/   # Развертывание и провижининг
│   │   ├── verify-stack/         # Сквозная проверка и тесты здоровья
│   │   ├── manage-secrets/       # Генерация, маскирование и ротация секретов
│   │   ├── studio-windows-access/# Интеграция с браузером Windows 11 и hosts
│   │   ├── secure-mcp/           # Безопасный туннель и конфигурация MCP
│   │   ├── tri-branch-workflow/  # Ворктри, проверки, PR и продвижение веток
│   │   ├── release-version/      # Повышение SemVer в VERSION и CHANGELOG.md
│   │   └── github-readiness-audit/ # Аудит автономности и настройка GitHub Free
│   ├── agents/                   # Специализированные субагенты
│   ├── hooks/                    # Установщик Git-хуков и гейты pre-commit / pre-push
│   ├── hooks.json                # Включённые обработчики PreToolUse и PostToolUse
│   ├── mcp_config.json           # Определение серверов Model Context Protocol
│   ├── scripts/                  # Скрипты автоматизации, форматирования и аудита
│   │   ├── lib/common.sh         # Общие функции логирования и определения корня репозитория
│   │   ├── lib/os_matrix_def.sh  # Матрица Ubuntu LTS и проверка SHA-256 code_tree_hash
│   │   ├── lib/vmware_ctl.sh     # Безопасные обёртки vmrun.exe, гарды clone-* и RAM
│   │   ├── run-vmware-matrix.sh  # Последовательный раннер VMware E2E (1 VM за раз)
│   │   ├── dev-workflow.sh       # Оркестратор трёхветкового цикла (worktree, check, PR, release)
│   │   ├── format-code.sh        # Форматирование скриптов через shfmt (--check / --fix)
│   │   ├── audit-magic-numbers.sh# Аудит отсутствия захардкоженных IP и портов
│   │   ├── audit-github.sh       # Аудит файлов управления, ссылок и автономности
│   │   ├── audit-secrets.sh      # Аудит отсутствия секретов и операционных литералов
│   │   ├── check-readme-sync.sh  # Проверка синхронизации документации
│   │   ├── check-tools.sh        # Проверка 11 инструментов разработки и CI (fail-closed)
│   │   ├── release-version.sh    # Бамп версии SemVer в VERSION и CHANGELOG.md
│   │   ├── worktree-cleanup.sh   # Безопасная очистка worktree и слитых веток
│   │   ├── bootstrap-github.sh   # Настройка GitHub-репозитория под план Free
│   │   ├── configure-branch-protection.sh # Строгая защита веток публичного репо
│   │   ├── post-tool-audit.sh    # Обработчик PostToolUse проверки
│   │   └── pre-tool-audit.sh     # Обработчик PreToolUse гейта безопасности
│   └── plugins/                  # Плагины рабочей области (supabase-stack-ops)
├── cache/                        # Локальное хранилище кэша сертификатов и образов
│   ├── certs/                    # Архивы Let's Encrypt (stage, prod)
│   └── images/                   # Архивы образов контейнеров (*.tar) и манифест
├── config/
│   ├── supabase-stack.conf.example # Пример безопасной конфигурации
│   ├── vmware-lab.conf.example   # Пример конфигурации VMware-лаборатории (заглушки)
│   ├── supabase-stack.conf       # Активная конфигурация (в .gitignore)
│   ├── vmware-lab.conf           # Локальная конфигурация VMware (в .gitignore, chmod 600)
│   └── dev-root-ca.crt           # Корневой сертификат Dev CA для Windows 11
├── docs/                         # Техническая документация проекта
│   ├── README.md                 # Каталог документации
│   ├── architecture.md           # Архитектура и модель безопасности
│   ├── production-guide.md       # Руководство по эксплуатации в Production
│   ├── plan.md                   # Архитектурный план
│   ├── toolchain.md              # Матрица установки и проверки 11 инструментов
│   ├── adr/                      # Архитектурные решения (ADR)
│   │   └── 0001-github-free-public-cicd-architecture.md
│   └── walkthrough.md            # Отчеты о тестировании и верификации
├── overlays/
│   └── docker-compose.custom.yml # Оверлей Compose для шаблонов email и dev SSL
├── scripts/                      # Скрипты автоматизации для Windows 11
│   ├── Manage-HostsFile.ps1      # Управление файлом hosts с бэкапом и восстановлением
│   ├── Start-McpTunnel.ps1       # Оркестратор защищенного MCP SSH-туннеля для Windows 11
│   └── Modules/HostsManager/     # Модуль PowerShell (PSM1 / PSD1)
├── templates/
│   └── email/                    # Адаптивные HTML-шаблоны транзакционных писем
├── tests/
│   ├── test_cli.sh               # Тесты парсера CLI и аргументов
│   ├── test_common.sh            # Тесты базовых утилит lib/common.sh
│   ├── test_mask.sh              # Тесты маскирования секретов
│   ├── test_config.sh            # Тесты парсера конфигурации
│   ├── test_ssl.sh               # Тесты генерации сертификатов OpenSSL SAN
│   ├── test_cache.sh             # Тесты локального кэша сертификатов и образов
│   ├── test_hosts.sh             # Тесты модуля управления hosts
│   ├── test_docker.sh            # Тесты интеграции с Docker
│   ├── test_docker_perimeter.sh  # Тесты автономной изоляции периметра DOCKER-USER
│   ├── test_port_guard.sh        # Тесты проверки конфликтов портов и политики прокси
│   ├── test_modules.sh           # Тесты модулей ядра стека
│   ├── test_upstream_sync.sh     # Тесты синхронизации supabase-master с upstream Git
│   ├── test_agents.sh            # Тесты каталога кастомизаций Antigravity
│   ├── test_contracts.sh         # Поведенческие тесты безопасности и контрактов
│   ├── test_security_core.bats   # Юнит-тесты bats-core
│   ├── test_preflight.sh         # Тесты констант и проверки зеркал
│   ├── test_mcp.sh               # Модульные тесты Model Context Protocol (MCP)
│   ├── test_ssh.sh               # Тесты SSH, SCP и Jump-хоста
│   ├── test_security_remediations.sh # Тесты безопасности, прав доступа, оверлеев и флагов
│   ├── test_readme_sync.sh       # Тесты синхронизации документации
│   ├── test_vmware_matrix.sh     # Тесты гардов безопасности VMware и аттестации матрицы
│   ├── live_server_smoke.sh      # Опциональный smoke-тест на реальном сервере
│   ├── coverage_analyzer.py      # Анализатор покрытия кода и неиспользуемых функций
│   └── run_all.sh                # Главный скрипт запуска всей тестовой сюиты
├── supabase-master/              # Официальный репозиторий Supabase (read-only)
│   └── docker/                   # Вендорные файлы Compose и утилиты
├── supabase-stack.sh             # Символическая ссылка на bin/supabase-stack
├── VERSION                       # Единый источник правды версии SemVer
├── CHANGELOG.md                  # Журнал изменений (Keep a Changelog)
├── LICENSE                       # Лицензия проекта (MIT)
├── SECURITY.md                   # Политика безопасности и порядок отчётов об уязвимостях
├── CONTRIBUTING.md               # Правила трёхветковой разработки и оформления PR
├── Makefile                      # Единые цели линтинга, тестов, аудитов и Git-цикла
├── .editorconfig                 # Стандарты отступов и окончаний строк
├── .yamllint.yml                 # Конфигурация проверки YAML
├── .gitleaks.toml                # Правила и исключения сканера секретов Gitleaks
├── .pre-commit-config.yaml       # Конфигурация pre-commit хуков
├── .gitignore                    # Защита конфиденциальных данных от коммита
├── .gitattributes                # Фиксация окончаний строк LF
├── README.md                     # Документация на английском языке
└── README_RU.md                  # Полная документация на русском языке
```

---

## 4. Поддерживаемые операционные системы и требования

### Поддерживаемые серверные ОС
Целевые серверы строго ограничены **Ubuntu Server 24.04 LTS** и **Ubuntu Server 26.04 LTS** (`ID="ubuntu"`, `VERSION_ID` — `24.04` или `26.04`):
- **Ubuntu Server 24.04 LTS** (`noble`) с systemd, APT и Docker Engine
- **Ubuntu Server 26.04 LTS** (`resolute`) с systemd, APT и Docker Engine
- Любые другие дистрибутивы Linux и неподдерживаемые версии Ubuntu отклоняются на этапе предварительной проверки ОС.

### Минимальные зависимости оператора (Runtime)
Минимальный набор утилит на рабочей машине для запуска `bin/supabase-stack`:
- `bash` (v4.4+)
- `ssh`, `scp` (клиент OpenSSH)
- `curl` (v7.81+), `jq` (v1.6+)
- `openssl` (v1.1+)

### Инструментарий разработчика и CI (11 обязательных инструментов)
Для разработки, линтинга, сканирования безопасности и тестирования требуются все **11 инструментов** ниже. Команда `make check-tools` выводит версии и пути; при отсутствии любого инструмента или плагина Docker Compose v2 она завершается с ошибкой (fail-closed). Подробные рецепты для рабочих станций и CI см. в [`docs/toolchain.md`](docs/toolchain.md).

| Инструмент | Назначение | Мин. версия / Команда проверки |
|:---|:---|:---|
| `shellcheck` | Статический анализ shell-скриптов | `v0.9+` — `shellcheck --version` |
| `shfmt` | Форматирование shell-скриптов (`-i 4 -ci`) | `v3.6+` — `shfmt --version` |
| `actionlint` | Линтинг GitHub Actions workflow | `v1.6+` — `actionlint --version` |
| `yamllint` | Линтинг YAML-конфигов и workflow | `v1.30+` — `yamllint --version` |
| `gitleaks` | Сканирование секретов (код и история) | `v8.18+` — `gitleaks version` |
| `kcov` | Реальное покрытие выполнения Bash-кода | `v40+` — `kcov --version` |
| `trivy` | Сканирование FS, IaC, misconfig и секретов | `v0.50+` — `trivy --version` |
| `docker` | Docker Engine + Compose v2 контракт-тесты | `v24+ / Compose v2.20+` — `docker --version && docker compose version` |
| `gh` | GitHub CLI (PR, защита веток, проверки) | `v2.40+` — `gh --version` |
| `jq` | Структурированный парсинг JSON (скрипты, хуки, CI) | `v1.6+` — `jq --version` |
| `bats` | Фреймворк юнит-тестов Bash (`bats-core`) | `v1.9+` — `bats --version` |

> **Политика цепочки поставок**: Никогда не запускайте непроверенные удалённые скрипты (`curl ... | sudo bash`). Устанавливайте инструменты только из официальных APT-репозиториев с подписью GPG или из закреплённых архивов релизов с проверкой SHA-256 в `$HOME/.local/bin` или `/usr/local/bin`.

#### Установка на Ubuntu 24.04 / 26.04 и WSL
```bash
# 1. Официальные пакеты Ubuntu APT
sudo timeout 60s apt-get update -qq
sudo timeout 180s apt-get install -y shellcheck shfmt yamllint kcov jq bats

# 2. Закреплённые релизы с проверкой SHA-256 (actionlint, gitleaks -> $HOME/.local/bin)
# Скачайте архив релиза и файл контрольных сумм, проверьте через sha256sum -c, затем распакуйте.
# Полные команды: docs/toolchain.md

# 3. Официальные APT-репозитории с подписью GPG (docker, gh, trivy)
# В WSL2 Docker обычно предоставляется через интеграцию Docker Desktop WSL.
# Для работы kcov в WSL/контейнерах требуется разрешение ptrace.

# 4. Проверка всех 11 инструментов и Docker Compose v2 (fail-closed)
make check-tools
```

> **Опциональный линтинг PowerShell**: `pwsh`, `PSScriptAnalyzer` и `Pester` могут использоваться для проверки скриптов в `scripts/`. Команда `make check-tools` сообщает об их статусе без ошибки на Linux CI, где PowerShell отсутствует.

---

## 5. Единая конфигурация (`config/supabase-stack.conf`)

1. Создайте рабочий файл конфигурации на основе шаблона:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   chmod 600 config/supabase-stack.conf
   ```
2. Укажите параметры серверов, домены, учетные данные и настройки SMTP в `config/supabase-stack.conf`:

```ini
# Глобальные параметры стека
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"
STACK_ENABLE_CUSTOM_EMAIL="true"
MCP_MODE="disabled"
MCP_LOCAL_PORT=8000
DOCKER_REGISTRY_MIRROR="" # опционально: "<DOCKER_REGISTRY_MIRROR>"

# Публичные порты edge-прокси и политика разрешения конфликтов портов
HTTP_PORT="80"
HTTPS_PORT="443"
PROXY_BIND_ADDR="0.0.0.0"           # Укажите 127.0.0.1 при работе за внешним reverse proxy
PORT_CONFLICT_POLICY="fail"         # "fail" (по умолчанию) | "stop-host-nginx"

# Глобальная конфигурация релея SMTP
SMTP_HOST="<SMTP_HOST>"
SMTP_PORT="587"
SMTP_USER="<SMTP_USER>"
SMTP_PASS="your_smtp_password"
SMTP_ADMIN_EMAIL="<SMTP_ADMIN_EMAIL>"
SMTP_SENDER_NAME="Supabase Stack"

# Централизованный Jump-хост / Bastion Gateway (опционально)
USE_JUMP_HOST="false"
JUMP_HOST="<JUMP_HOST_IP>"
JUMP_PORT="22"
JUMP_USER="bastion"
JUMP_AUTH_METHOD="key"              # "key" | "password" | "both"
JUMP_SSH_KEY="~/.ssh/id_ed25519"
JUMP_PASS=""

# Окружение Dev (локальная машина / Linux в VMware)
DEV_HOST="<DEV_HOST_IP>"
DEV_PORT="22"                       # SSH-порт целевого сервера (например, 22 или кастомный порт)
DEV_USER="developer"
DEV_AUTH_METHOD="password"          # "password" | "key" | "both"
DEV_PASS="<DEV_PASSWORD>"
DEV_DOMAIN="<DEV_DOMAIN>"
DEV_SSL_MODE="self-signed"
DEV_CERTBOT_EMAIL="admin@<DEV_DOMAIN>"
DEV_SUDO_PASS="<DEV_PASSWORD>"

# Окружение Stage (облачный Staging VPS)
STAGE_HOST="<STAGE_HOST_IP>"
STAGE_PORT="22"                     # SSH-порт целевого сервера (например, 22 или кастомный порт)
STAGE_USER="root"
STAGE_AUTH_METHOD="password"
STAGE_PASS="<STAGE_PASSWORD>"
STAGE_DOMAIN="<STAGE_DOMAIN>"
STAGE_SSL_MODE="letsencrypt"
STAGE_CERTBOT_EMAIL="admin@<STAGE_DOMAIN>"
STAGE_SUDO_PASS=""

# Окружение Prod (облачный Production VPS)
PROD_HOST="<PROD_HOST_IP>"
PROD_PORT="22"                      # SSH-порт целевого сервера (например, 22 или кастомный порт)
PROD_USER="deployer"
PROD_AUTH_METHOD="key"
PROD_PASS=""
PROD_SSH_KEY="~/.ssh/id_ed25519"
PROD_DOMAIN="<PROD_DOMAIN>"
PROD_SSL_MODE="letsencrypt"
PROD_CERTBOT_EMAIL="admin@<PROD_DOMAIN>"
PROD_SUDO_PASS=""
```

---

## 6. Централизованный Jump-хост / Bastion Gateway

Когда целевые серверы находятся в закрытых подсетях или в среде с ограниченной внешней маршрутизацией TCP, все операции управления и развёртывания могут проксироваться через централизованный Jump-хост (SSH Bastion).

### Единая секция конфигурации
Параметры Jump-хоста задаются один раз в секции 6 файла `config/supabase-stack.conf`:
- `USE_JUMP_HOST`: Политика по умолчанию (`true` — использовать всегда, `false` — прямое подключение).
- `JUMP_HOST`: IP-адрес или доменное имя бастиона.
- `JUMP_PORT`: Порт SSH бастиона (по умолчанию: `22`).
- `JUMP_USER`: Имя пользователя на бастионе.
- `JUMP_AUTH_METHOD`: Способ аутентификации (`key`, `password` или `both`).
- `JUMP_SSH_KEY`: Путь к приватному SSH-ключу бастиона.
- `JUMP_PASS`: Пароль бастиона (безопасно передается через headless `SSH_ASKPASS`).

### Активация через флаги CLI
Маршрутизацию через Jump-хост можно принудительно включить или отключить для любой команды:
```bash
# Принудительно направить операцию через Jump-хост
./bin/supabase-stack -e stage --jump check-connection
./bin/supabase-stack -e prod -j setup
./bin/supabase-stack -e stage --use-jump verify

# Принудительно подключиться напрямую (в обход Jump-хоста)
./bin/supabase-stack -e stage --no-jump check-connection
./bin/supabase-stack -e prod --direct setup
```

---

## 7. Автоматическое безопасное обновление SSH known_hosts

### Проблема устаревших ключей
При переустановке ОС или пересоздании виртуальной машины сервер генерирует новую пару SSH-ключей хоста. В файле `~/.ssh/known_hosts` на рабочей машине остается старый отпечаток, и любые попытки подключения блокируются ошибкой:
`WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!`.

### Безопасное автоматическое решение (`lib/known_hosts.sh`)
В отличие от опасного удаления всего файла (`rm ~/.ssh/known_hosts`), Supabase Stack выполняет точечную очистку:
1. **Точечное удаление**: Выполняются команды `ssh-keygen -R <host>` и `ssh-keygen -R [<host>]:<port>` только для конкретного хоста и его портов. Все остальные записи других серверов остаются в полной безопасности.
2. **Бэкап с точностью до миллисекунд**: Перед любым изменением автоматически создается резервная копия `known_hosts.bak.YYYYMMDD_HHMMSS_mmm`.
3. **Политика Accept-New**: Используется `-o StrictHostKeyChecking=accept-new` для автоматического принятия легитимных новых ключей без интерактивных запросов.
4. **Специальные команды и флаги**:
```bash
# Точечно удалить старые ключи целевого хоста
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage clean-known-hosts

# Точечно удалить и сразу отсканировать свежие ключи через ssh-keyscan
./bin/supabase-stack -e prod refresh-known-hosts

# Автоматически очистить known_hosts прямо при выполнении setup
./bin/supabase-stack -e stage setup --clean-known-hosts
```

---

## 8. Справочник команд CLI и всех рабочих флагов

### Глобальные параметры CLI
Каждая команда поддерживает следующие глобальные опции:

| Флаг | Короткий | Аргумент | Описание |
|:---|:---|:---|:---|
| `--env` | `-e` | `<dev\|stage\|prod>` | Целевое окружение (по умолчанию: `dev`) |
| `--config` | `-c` | `<file>` | Путь к файлу конфигурации (по умолчанию: `config/supabase-stack.conf`) |
| `--jump`, `--use-jump` | `-j` | Нет | Принудительно маршрутизировать операцию через централизованный Jump-хост |
| `--no-jump`, `--direct` | | Нет | Принудительно подключиться напрямую к IP хоста (в обход Jump-хоста) |
| `--clean-known-hosts` | | Нет | Безопасно удалить старые ключи хоста из `known_hosts` перед запуском |
| `--update-supabase-master` | | Нет | Клонировать или обновить (fast-forward) локальный `supabase-master/` из `git@github.com:supabase/supabase.git` |
| `--studio-credentials` | `-s` | Нет | Отобразить URL, логин и пароль Supabase Studio (может запускаться без команды) |
| `--help` | `-h` | Нет | Показать справку по командам и флагам |
| `--version` | `-v` | Нет | Вывести версию оркестратора (`v1.0.0`) |

---

### Команды развёртывания и жизненного цикла

#### `setup` (синоним: `init`)
Устанавливает пакеты ОС и Docker Engine, настраивает автономную изоляцию периметра контейнеров `DOCKER-USER`, синхронизирует проектные файлы, настраивает `.env`, генерирует сертификаты SSL, подключает оверлеи Compose, запускает контейнеры и переназначает права на схему БД.
- **Поддерживаемые флаги**:
  - `--skip-deps`: Пропустить установку системных пакетов и Docker Engine (если уже установлены).
  - `--with-aws`: Установить пакет AWS CLI v2 на целевой хост.
  - `-p`, `--project-dir <dir>`: Задать каталог установки на удаленном сервере (по умолчанию `/opt/supabase-project`).
  - `-y`, `--yes`: Автоматически соглашаться на все запросы.
  - `-j`, `--jump`, `--use-jump`: Маршрутизировать операцию через Jump-хост.
  - `--no-jump`, `--direct`: Прямое подключение (в обход Jump-хоста).
  - `--clean-known-hosts`: Безопасно очистить устаревшие ключи `known_hosts` перед подключением.
  - `--update-images`: Скачать свежие образы из Docker Registry и обновить локальный кэш образов.
  - `--skip-image-cache`, `--no-image-cache`: Не использовать локальный кэш образов при развёртывании.
  - `--force-renewal`: Принудительно выпустить новые сертификаты Let's Encrypt в обход кэша.

```bash
# Базовое развёртывание на dev с кэшированием образов и изоляцией DOCKER-USER
./bin/supabase-stack -e dev setup

# Развёртывание на stage через Jump-хост
./bin/supabase-stack -e stage setup -j

# Развёртывание на prod через Jump-хост с очисткой known_hosts и обновлением сертификата
./bin/supabase-stack -e prod setup --clean-known-hosts --force-renewal -j
```

#### `start` (синоним: `up`)
Запускает все контейнеры стека командой `docker compose up -d --wait --wait-timeout 300`. Принимает дополнительные аргументы Compose.
```bash
./bin/supabase-stack -e dev start
```

#### `stop` (синоним: `down`)
Останавливает стек контейнеров командой `docker compose down`. Принимает дополнительные аргументы Compose.
```bash
./bin/supabase-stack -e dev stop
```

#### `restart [service...]`
Перезапускает весь стек или конкретные сервисы. Поддерживает флаг `--except` для исключения сервисов из перезапуска.
```bash
# Перезапуск всего стека
./bin/supabase-stack -e dev restart

# Перезапуск определенных сервисов
./bin/supabase-stack -e dev restart kong auth

# Перезапуск всех сервисов кроме базы данных и шлюза kong
./bin/supabase-stack -e dev restart --except db kong
```

#### `recreate [service...]`
Принудительно пересоздает контейнеры стека или конкретные сервисы. Поддерживает `--except`.
```bash
./bin/supabase-stack -e dev recreate
./bin/supabase-stack -e dev recreate studio
./bin/supabase-stack -e dev recreate --except db
```

#### `status` (синоним: `ps`)
Отображает список запущенных контейнеров, их состояние здоровья (healthcheck) и опубликованные порты.
```bash
./bin/supabase-stack -e dev status
./bin/supabase-stack -e stage -j ps
```

#### `logs [service]`
Выводит и отслеживает поток логов для всего стека или выбранного контейнера.
```bash
./bin/supabase-stack -e dev logs
./bin/supabase-stack -e dev logs auth
./bin/supabase-stack -e stage -j logs rest
```

#### `pull`
Загружает обновленные образы контейнеров из реестра согласно активным файлам Compose.
```bash
./bin/supabase-stack -e dev pull
```

#### `update [options]`
Обновляет развёрнутый стек на месте с помощью оригинального скрипта `update.sh`.
- **Поддерживаемые флаги**:
  - `--dry-run`: Проверить наличие обновлений без внесения изменений.
  - `--to <tag>`: Целевой релиз или git-тег.
  - `--from <ref>`: Исходный релиз или коммит.
  - `-y`, `--yes`: Пропустить подтверждение.
```bash
./bin/supabase-stack -e stage -j update --dry-run
./bin/supabase-stack -e prod -j update -y
```

#### `reset [-y]`
Сбрасывает стек, удаляя контейнеры и очищая постоянные тома данных с помощью `reset.sh`.
- **Поддерживаемые флаги**:
  - `-y`: Пропустить интерактивный запрос подтверждения.
```bash
./bin/supabase-stack -e dev reset -y
```

#### `upstream-setup [args...]`
Напрямую вызывает оригинальный вендорный скрипт `setup.sh` с передачей параметров:
`-p <dir>`, `--skip-deps`, `--with-aws`, `--ref <ref>`, `--head`, `-y`.
```bash
./bin/supabase-stack -e dev upstream-setup --skip-deps -y
```

#### `--update-supabase-master` (или `update-supabase-master`)
Безопасно клонирует или обновляет (fast-forward) локальный каталог `supabase-master/` (путь вычисляется динамически относительно корня репозитория) из официального upstream Git (`DEFAULT_SUPABASE_UPSTREAM_REPO="git@github.com:supabase/supabase.git"`). Гарантирует неизменность файлов Supabase, проверяет чистоту рабочего дерева, задаёт явные таймауты SSH/Git и сверяет URL `origin`.
- **Поддерживаемые параметры**:
  - `--ref <branch|tag>`: Указать целевую ветку или тег upstream (по умолчанию отслеживает `HEAD` / `SUPABASE_UPSTREAM_REF`).
  - `--repo <url>`: Переопределить URL upstream-репозитория Git (по умолчанию `SUPABASE_UPSTREAM_REPO`).
  - `--dir <path>`: Переопределить локальный целевой каталог (по умолчанию `<repo_root>/supabase-master`).
  - `--depth <N>`: Глубина клонирования/получения (`1` по умолчанию; `0` для полной истории).
```bash
./bin/supabase-stack --update-supabase-master
./bin/supabase-stack --update-supabase-master --ref master
```

---

### Криптографические ключи и управление доступом

#### `generate-keys`
Генерирует секреты JWT и криптографические ключи с помощью оригинального скрипта `utils/generate-keys.sh` с маскированием вывода.
- **Поддерживаемые флаги**:
  - `--update-env`: Записать сгенерированные ключи в удаленный файл `.env`.
  - `--unmask`: Вывести открытые секреты в консоль терминала.
```bash
./bin/supabase-stack -e dev generate-keys --update-env
```

#### `add-new-auth-keys`
Генерирует пару асимметричных ключей EC P-256 и непрозрачные API-ключи с помощью `utils/add-new-auth-keys.sh` с маскированием.
- **Поддерживаемые флаги**:
  - `--update-env`: Записать сгенерированную пару ключей и JWKS в `.env`.
  - `--unmask`: Показать открытые сгенерированные ключи в выводе.
```bash
./bin/supabase-stack -e dev add-new-auth-keys --update-env
```

#### `rotate-new-api-keys` (синоним: `rotate-keys`)
Ротирует непрозрачные API-ключи (`sb_publishable_`, `sb_secret_`) с маскированием консоли.
- **Поддерживаемые флаги**:
  - `--update-env`: Сохранить новые ключи в `.env`.
  - `--unmask`: Показать открытые ключи в терминале.
```bash
./bin/supabase-stack -e prod -j rotate-new-api-keys --update-env
```

#### `upgrade-pg17`
Выполняет миграцию кластера PostgreSQL с версии 15 на версию 17 через `utils/upgrade-pg17.sh`.
- **Поддерживаемые флаги**:
  - `--yes`: Пропустить подтверждение миграции.
```bash
./bin/supabase-stack -e dev upgrade-pg17 --yes
```

#### `db-passwd`
Обновляет пароли пользователей базы данных PostgreSQL через `utils/db-passwd.sh`.
```bash
./bin/supabase-stack -e dev db-passwd
```

#### `reassign-owner`
Переназначает владельца всех таблиц, представлений, последовательностей и типов в схеме `public` с `supabase_admin` на роль `postgres`.
```bash
./bin/supabase-stack -e dev reassign-owner
```

#### `remove-superuser`
Применяет модель безопасности без прав суперпользователя: снимает права суперпользователя с роли `postgres`, переназначает владение объектами и корректирует привилегии.
```bash
./bin/supabase-stack -e dev remove-superuser
```

---

### Конфигурация, инспекция и секреты

#### `config`
Выводит текущий список активных слоев Compose из переменной `COMPOSE_FILE`.
- **Подкоманды**:
  - `config add <name>...`: Добавить один или несколько слоев оверлеев (напр. `logs`, `nginx`, `pg17`).
  - `config remove <name>...`: Удалить слой оверлея.
```bash
# Просмотр активных слоев
./bin/supabase-stack -e dev config

# Добавление оверлея
./bin/supabase-stack -e dev config add pg17

# Удаление оверлея
./bin/supabase-stack -e dev config remove pg17
```

#### `compose-config`
Формирует и выводит полный результирующий YAML-файл объединенной конфигурации Docker Compose.
```bash
./bin/supabase-stack -e dev compose-config
```

#### `secrets`
Отображает пароли баз данных, секреты JWT и ключи API с маскированием консоли.
- **Поддерживаемые флаги**:
  - `--unmask`: Показать открытые значения секретов в терминале.
```bash
# Маскированный вывод (безопасен для логов)
./bin/supabase-stack -e dev secrets

# Открытый вывод (при явной авторизации)
./bin/supabase-stack -e dev secrets --unmask
```

#### `inspect <service>`
Выполняет `docker inspect` для контейнера указанного сервиса.
```bash
./bin/supabase-stack -e dev inspect db
./bin/supabase-stack -e dev inspect kong
```

#### `printenv <service>`
Выводит список переменных окружения, переданных внутрь работающего контейнера.
```bash
./bin/supabase-stack -e dev printenv auth
```

#### `studio-credentials` (синоним: `studio-creds`, флаг: `-s`)
Выводит URL доступа к Supabase Studio, имя пользователя HTTP Basic Auth и сгенерированный пароль.
```bash
./bin/supabase-stack -e dev studio-credentials
./bin/supabase-stack -e stage -j --studio-credentials
```

---

### Проверка, периметр и вспомогательные утилиты

#### `check-urls`
Предварительная валидация внешних зеркал и точек загрузки (GPG-репозитории Docker, архив AWS CLI v2, репозиторий Supabase на GitHub).
```bash
./bin/supabase-stack check-urls
```

#### `check-connection`
Проверяет сетевую доступность и SSH-аутентификацию на настроенном порту (`DEV_PORT`, `STAGE_PORT` или `PROD_PORT`).
```bash
./bin/supabase-stack -e dev check-connection
./bin/supabase-stack -e stage -j check-connection
```

#### `clean-known-hosts` / `refresh-known-hosts`
Безопасно очищает устаревшие отпечатки целевого хоста, домена и Jump-хоста из файла `~/.ssh/known_hosts` (с созданием миллисекундного бэкапа) и сканирует свежие ключи.
```bash
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage refresh-known-hosts
```

#### `docker-perimeter` (синоним: `perimeter`)
Настраивает автономную изоляцию периметра контейнеров Docker через `lib/docker_perimeter.sh`: включает `net.ipv4.ip_forward=1`, настраивает цепочку `DOCKER-USER` для блокировки внешнего доступа из WAN к портам контейнеров (`5432`, `6543`, `8000`) с разрешением только `ESTABLISHED,RELATED`, `127.0.0.1/32`, подсетей RFC1918 и `HTTP_PORT`/`HTTPS_PORT`, а также сохраняет правила через выделенный systemd-сервис `supabase-docker-perimeter.service` (`/usr/local/sbin/supabase-docker-perimeter.sh`) без вмешательства в `INPUT`/`OUTPUT`, UFW, firewalld, SSH, fail2ban или `/etc/iptables/rules.v*`.
```bash
./bin/supabase-stack -e dev docker-perimeter
./bin/supabase-stack -e stage -j perimeter
./bin/supabase-stack -e prod -j docker-perimeter
```

#### `check-perimeter`
Проверяет состояние цепочки `DOCKER-USER`, связь `FORWARD -> DOCKER-USER`, завершающее правило `DROP`, `net.ipv4.ip_forward=1`, активность и автозапуск `supabase-docker-perimeter.service`, а также отсутствие конфликтующих пакетов сохранения netfilter на целевом сервере.
```bash
./bin/supabase-stack -e dev check-perimeter
./bin/supabase-stack -e stage -j check-perimeter
./bin/supabase-stack -e prod -j check-perimeter
```

#### `verify`
Запускает строгий гейт сквозной проверки (возвращает ненулевой код при любом сбое): состояние и healthcheck всех контейнеров, права `0600` на `.env`/`.env.bak.*`/`privkey.pem` и отсутствие `.old`-артефактов, авторизованный доступ к Studio по HTTPS, GoTrue Auth `/health`, PostgREST `/rest/v1/` (legacy `SERVICE_ROLE_KEY` и `SUPABASE_SECRET_KEY`), асимметричный JWKS `/.well-known/jwks.json`, S3 Gateway `/storage/v1/s3` с проверкой SigV4, Logflare analytics `/health`, Vector collector `/health`, все 10 переменных `GOTRUE_MAILER_*` в контейнере и HTTP `200` шаблонов писем, владение объектами базы данных, изоляцию Studio MCP Server (WAN `403`/`401` и проверка loopback JSON-RPC при включённом режиме), сохранность `/etc/sysctl.d/99-supabase-stack.conf` (`ip_forward` + `disable_ipv6`), изоляцию периметра `DOCKER-USER` и отчёт о сохранности `ufw`.
```bash
./bin/supabase-stack -e dev verify
./bin/supabase-stack -e stage -j verify
./bin/supabase-stack -e prod -j verify
```

#### `mcp-tunnel` / `mcp-tunnel-stop` / `mcp-config` / `mcp-status`
Управление защищённым подключением к Model Context Protocol через зашифрованный SSH-туннель (`-o ExitOnForwardFailure=yes`, валидация IPv4-адреса шлюза Docker для Envoy RBAC и автоматическая проверка loopback JSON-RPC `initialize` в фоновом режиме) в соответствии с официальным стандартом Supabase:
```bash
# Поднять зашифрованный SSH-туннель (проброс локального порта 8000 на 127.0.0.1:8000 удаленного хоста, интерактивный режим)
./bin/supabase-stack mcp-tunnel dev

# Запустить SSH-туннель в фоновом режиме на указанном локальном порту
./bin/supabase-stack mcp-tunnel stage --port 8000 --background

# Завершить активный фоновый SSH-туннель (алиас: mcp-tunnel-stop)
./bin/supabase-stack mcp-tunnel stop stage
./bin/supabase-stack mcp-tunnel-stop stage

# Сгенерировать готовые сниппеты конфигураций AI-клиентов (режимы read-only и read-write для Google Antigravity)
./bin/supabase-stack mcp-config dev

# Проверить статус изоляции MCP и привязку портов на целевом сервере
./bin/supabase-stack mcp-status dev
```

Для рабочих станций под управлением Windows 11 предусмотрен скрипт PowerShell [`scripts/Start-McpTunnel.ps1`](scripts/Start-McpTunnel.ps1):
```powershell
# Интерактивный туннель к dev-окружению
.\scripts\Start-McpTunnel.ps1 -Environment dev

# Фоновый туннель к staging VPS
.\scripts\Start-McpTunnel.ps1 -Environment stage -Background

# Остановка активного туннеля на порту 8000
.\scripts\Start-McpTunnel.ps1 -Stop -LocalPort 8000
```

#### `reboot [options]`
Выполняет корректную перезагрузку целевого хоста. При указании флага `--wait` (`-w`) ожидает завершения перезагрузки ядра (подтверждается сменой `/proc/sys/kernel/random/boot_id`), восстановления SSH и возврата аптайма хоста.
- **Поддерживаемые флаги**:
  - `-w`, `--wait`: Ожидать восстановления доступности хоста по SSH с новым идентификатором загрузки.
  - `--timeout <seconds>`: Максимальное время ожидания восстановления в секундах (по умолчанию: 120s).
```bash
# Перезагрузка без ожидания восстановления
./bin/supabase-stack -e dev reboot

# Перезагрузка с автоматическим ожиданием восстановления
./bin/supabase-stack -e stage reboot --wait
./bin/supabase-stack -e prod --jump reboot --wait
```

#### `hosts [options]`
Показывает или применяет локальные сопоставления доменов для `/etc/hosts` и Windows 11.
- **Поддерживаемые флаги**:
  - *(без флагов)*: Показывает строки для добавления в `/etc/hosts` и Windows.
  - `-w`, `--windows`: Выводит команды PowerShell для скрипта `Manage-HostsFile.ps1`.
  - `--apply`: Автоматически добавляет или обновляет запись в `/etc/hosts` с созданием бэкапа.
```bash
# Просмотр строк сопоставления
./bin/supabase-stack -e dev hosts

# Просмотр команд для Windows 11
./bin/supabase-stack -e dev hosts --windows

# Автоматическое применение в /etc/hosts (требуются права root/sudo)
sudo ./bin/supabase-stack -e dev hosts --apply
```

#### `export-dev-ca [target_file]`
Экспортирует сгенерированный сертификат Dev Root CA (`dev-root-ca.crt`) с dev-машины для установки в доверенные корневые сертификаты Windows 11.
```bash
./bin/supabase-stack -e dev export-dev-ca
```

---

### Кэширование сертификатов и образов

#### `backup-certs [env]`
Сохраняет сертификаты Let's Encrypt, учетные записи ACME и параметры DH из тома `supabase_nginx_letsencrypt` в локальный архив `cache/certs/<env>/letsencrypt-certs.tar.gz`.
```bash
./bin/supabase-stack -e stage -j backup-certs
./bin/supabase-stack -e prod -j backup-certs
```

#### `restore-certs [env]`
Восстанавливает закэшированные сертификаты Let's Encrypt в том Docker на целевом сервере в обход лимитов ACME.
```bash
./bin/supabase-stack -e stage -j restore-certs
```

#### `cert-status [env]`
Отображает статус кэша сертификатов SSL, их валидность, соответствие домену и дату истечения срока действия.
```bash
./bin/supabase-stack -e stage cert-status
./bin/supabase-stack -e prod cert-status
```

#### `cache-images [force]`
Сохраняет образы контейнеров стека с удаленного сервера в локальный кэш `cache/images/*.tar` через потоковый SSH. Передайте `1` для принудительной перезаписи архивов.
```bash
./bin/supabase-stack -e dev cache-images
./bin/supabase-stack -e dev cache-images 1
```

#### `load-images`
Загружает локально закэшированные образы контейнеров в демон Docker целевой машины через потоковый SSH.
```bash
./bin/supabase-stack -e dev load-images
```

#### `update-images`
Загружает свежие версии образов контейнеров из публичного реестра и обновляет локальный кэш.
```bash
./bin/supabase-stack -e dev update-images
```

#### `image-status`
Отображает размер файлов кэша образов контейнеров, общий объем и манифест.
```bash
./bin/supabase-stack image-status
```

---

## 9. Маскирование секретов в терминале (Zero Terminal Secret Exposure)

Во время выполнения `setup` и операций с ключами (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`) все конфиденциальные данные в выводе терминала перехватываются и маскируются:

```text
===> Configuring target environment variables (.env)
Generating secrets and cryptographic keys (console output masked)...

JWT_SECRET=**************** [MASKED]
ANON_KEY=**************** [MASKED]
SERVICE_ROLE_KEY=**************** [MASKED]
SECRET_KEY_BASE=**************** [MASKED]
REALTIME_DB_ENC_KEY=**************** [MASKED]
VAULT_ENC_KEY=**************** [MASKED]
PG_META_CRYPTO_KEY=**************** [MASKED]
LOGFLARE_PUBLIC_ACCESS_TOKEN=**************** [MASKED]
LOGFLARE_PRIVATE_ACCESS_TOKEN=**************** [MASKED]
S3_PROTOCOL_ACCESS_KEY_ID=**************** [MASKED]
S3_PROTOCOL_ACCESS_KEY_SECRET=**************** [MASKED]
MINIO_ROOT_PASSWORD=**************** [MASKED]
POSTGRES_PASSWORD=**************** [MASKED]
DASHBOARD_PASSWORD=**************** [MASKED]

SUPABASE_PUBLISHABLE_KEY=**************** [MASKED]
SUPABASE_SECRET_KEY=**************** [MASKED]
JWT_KEYS=**************** [MASKED]
JWT_JWKS=**************** [MASKED]
```

Реальные сгенерированные секреты надежно сохраняются в файле `.env` на целевом сервере без изменения вендорных файлов. Чтобы просмотреть открытые ключи при наличии явной авторизации, используйте флаг `--unmask`:
```bash
./bin/supabase-stack -e dev generate-keys --unmask
```

---

## 10. Доступ к Supabase Studio из браузера Windows 11

### 1. Настройка разрешения доменных имен
Для настройки файла `C:\Windows\System32\drivers\etc\hosts` в Windows 11 используйте готовый скрипт `scripts/Manage-HostsFile.ps1`. Скрипт автоматически создает резервную копию перед модификацией и сбрасывает кэш DNS клиента.

Запустите PowerShell от имени **Администратора**:

**Добавить или обновить запись домена (с автоматическим бэкапом):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress <DEV_HOST_IP> -HostNames <DEV_DOMAIN>, dev.localhost
```

**Удалить запись домена (с автоматическим бэкапом):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames <DEV_DOMAIN>, dev.localhost
```

**Восстановить файл hosts из последней резервной копии:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Быстрый однострочный вариант без скрипта:*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n<DEV_HOST_IP> <DEV_DOMAIN> dev.localhost"
```

Проверка соединения:
```powershell
Test-NetConnection -ComputerName <DEV_DOMAIN> -Port 443
```

### 2. Установка корневого сертификата Dev Root CA (устраняет предупреждения браузера)
Экспортируйте Dev Root CA с dev-машины:
```bash
./bin/supabase-stack -e dev export-dev-ca
```

Установите сертификат в хранилище «Доверенные корневые центры сертификации» (PowerShell от имени Администратора):
```powershell
Import-Certificate -FilePath ".\config\dev-root-ca.crt" -CertStoreLocation Cert:\LocalMachine\Root
```

### 3. Открытие Studio в браузере
Перейдите по адресу:
```text
https://<DEV_DOMAIN>/
```
*(Или напрямую по адресу `https://<DEV_HOST_IP>/`)*

При появлении окна HTTP Basic Auth введите логин и пароль, полученные в следующем разделе.

---

## 11. Получение логина и пароля Studio

Получите URL, логин и пароль Supabase Studio для целевого окружения с помощью глобального флага:
```bash
./bin/supabase-stack -e dev --studio-credentials
```
Либо через команду:
```bash
./bin/supabase-stack -e dev studio-credentials
```

Вывод:
```text
================================================================================
                    Supabase Studio Access & Credentials
================================================================================
Environment:    dev
Target Host:    <DEV_HOST_IP> (Port: 443 / HTTPS)
Studio URL:     https://<DEV_DOMAIN>/
Direct IP URL:  https://<DEV_HOST_IP>/ (Subject to SAN certificate)
Username:       supabase
Password:       <GENERATED_STUDIO_PASSWORD>
================================================================================
```

Для Staging VPS:
```bash
./bin/supabase-stack -e stage -j --studio-credentials
```

Для Production VPS:
```bash
./bin/supabase-stack -e prod -j --studio-credentials
```

---

## 12. Подготовка и автономное развёртывание на все машины

Данный раздел содержит воспроизводимый порядок команд для автономной подготовки, развёртывания и верификации стека Supabase на **Dev**, **Stage** и **Prod** на любом чистом или предварительно настроенном сервере Linux.

### Автономные топологии развёртывания

```
                  ┌──────────────────────────────────────────────┐
                  │         Рабочая станция инженера             │
                  │              (./bin/supabase-stack)          │
                  └──────────────┬───────────────────────────────┘
                                 │
           ┌─────────────────────┼─────────────────────┐
           │ (Прямой SSH)        │ (SSH через Бастион) │ (SSH через Бастион)
           ▼                     ▼                     ▼
┌────────────────────────┐ ┌────────────────────────┐ ┌────────────────────────┐
│       DEV HOST         │ │      STAGE HOST        │ │      PROD HOST         │
│  (VMware / Linux)      │ │   (Облачный VPS #1)    │ │   (Облачный VPS #2)    │
├────────────────────────┤ ├────────────────────────┤ ├────────────────────────┤
│ • Supabase Stack       │ │ • Supabase Stack       │ │ • Supabase Stack       │
│ • Port Guard           │ │ • Port Guard           │ │ • Port Guard           │
│ • Периметр DOCKER-USER │ │ • Периметр DOCKER-USER │ │ • Периметр DOCKER-USER │
└────────────────────────┘ └────────────────────────┘ └────────────────────────┘
```

---

### Шаг 1: Конфигурация (`config/supabase-stack.conf`)

Убедитесь, что файл `config/supabase-stack.conf` заполнен актуальными параметрами серверов:
- `DEV_PORT`, `STAGE_PORT`, `PROD_PORT`: SSH-порт целевого сервера (например, `22` на чистом сервере или кастомный SSH-порт на настроенном хосте).
- `HTTP_PORT`, `HTTPS_PORT`, `PROXY_BIND_ADDR`, `PORT_CONFLICT_POLICY`: Параметры портов edge-прокси и политика при занятости порта (`"fail"` по умолчанию прерывает запуск до `docker compose up` с выводом PID; `"stop-host-nginx"` останавливает и отключает системный `nginx.service`).
- `USE_JUMP_HOST="true"` (или используйте флаг `-j` / `--jump`), если подключение к Stage и Prod требует проксирования через бастион.

---

### Шаг 2: Предварительная проверка внешних зеркал

Перед внесением изменений убедитесь в доступности upstream-репозиториев и зеркал:
```bash
./bin/supabase-stack check-urls
```

---

### Шаг 3: Проверка доступности и очистка known_hosts

Точечно очистите старые отпечатки ключей от прошлых установок ОС и подтвердите соединение со всеми машинами:

```bash
# 1. Dev-машина
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e dev check-connection

# 2. Staging VPS (через Jump-хост)
./bin/supabase-stack -e stage clean-known-hosts -j
./bin/supabase-stack -e stage check-connection -j

# 3. Production VPS (через Jump-хост)
./bin/supabase-stack -e prod clean-known-hosts -j
./bin/supabase-stack -e prod check-connection -j
```

---

### Шаг 4: Развёртывание стека Supabase и периметра Docker (Dev, Stage, Prod)

При выполнении `setup` оркестратор устанавливает Docker Engine, автоматически настраивает автономную изоляцию периметра `DOCKER-USER` (`lib/docker_perimeter.sh`), генерирует маскированные секреты, выпускает SSL-сертификаты и применяет модель базы данных без суперпользователя:

#### А. Окружение Dev (`dev`)
```bash
# Развёртывание стека (подготовка, периметр DOCKER-USER, генерация ключей, OpenSSL SAN SSL, запуск)
./bin/supabase-stack -e dev setup

# Добавление сопоставления домена в /etc/hosts на рабочей станции
sudo ./bin/supabase-stack -e dev hosts --apply

# Экспорт Dev Root CA для добавления в доверенные сертификаты Windows 11
./bin/supabase-stack -e dev export-dev-ca

# Получение учетных данных Studio
./bin/supabase-stack -e dev --studio-credentials
```

#### Б. Окружение Staging (`stage`)
```bash
# Развёртывание через Jump-хост (периметр DOCKER-USER, автоматический Let's Encrypt SSL, оверлеи Compose)
./bin/supabase-stack -e stage -j setup

# Получение учетных данных Studio
./bin/supabase-stack -e stage -j --studio-credentials

# Резервное копирование выпущенных сертификатов Let's Encrypt в локальный кэш
./bin/supabase-stack -e stage -j backup-certs
```

#### В. Окружение Production (`prod`)
```bash
# Развёртывание стека на Production (периметр DOCKER-USER, Let's Encrypt SSL, non-superuser Studio, SMTP-релей)
./bin/supabase-stack -e prod -j setup

# Получение учетных данных Studio
./bin/supabase-stack -e prod -j --studio-credentials

# Резервное копирование выпущенных сертификатов Let's Encrypt в локальный кэш
./bin/supabase-stack -e prod -j backup-certs
```

---

### Шаг 5: Проверка периметра и сквозное тестирование

Проверьте изоляцию контейнеров `DOCKER-USER` и выполните сквозную диагностику сервисов на всех узлах:

```bash
# Проверка Dev-машины
./bin/supabase-stack -e dev check-perimeter
./bin/supabase-stack -e dev verify

# Проверка Staging VPS
./bin/supabase-stack -e stage -j check-perimeter
./bin/supabase-stack -e stage -j verify

# Проверка Production VPS
./bin/supabase-stack -e prod -j check-perimeter
./bin/supabase-stack -e prod -j verify
```

Каждая проверка подтверждает:
1. Включён `net.ipv4.ip_forward=1`, а цепочка `DOCKER-USER` блокирует внешний доступ из WAN к портам контейнеров (`5432`, `6543`, `8000`), не затрагивая файрвол хоста (`UFW`/`firewalld`).
2. Все контейнеры Supabase (включая ожидание DNS `api-gw` в `nginx` и параметры Диффи-Хеллмана RFC 7919 `ffdhe2048` для Dev), HTTPS-прокси, шлюз S3 SigV4, конвейер Logflare/Vector, шаблоны email, владение объектами БД и изоляция MCP работают корректно (а живые проверки доступны через `tests/live_server_smoke.sh` с флагами `--expect-ufw-active`, `--test-docker-restart` и `--test-reboot`).

---

## 13. Безопасность: удаление прав суперпользователя

В соответствии с официальными рекомендациями безопасности Supabase:
1. Supabase Studio и Postgres-Meta подключаются к базе данных под стандартной ролью `postgres` вместо `supabase_admin`:
   - `POSTGRES_USER_READ_WRITE=postgres`
   - `PG_META_DB_USER=postgres`
2. Все объекты в схеме `public` (таблицы, представления, функции, типы) переназначаются с `supabase_admin` на роль `postgres`.
3. Автоматическая проверка `verify` подтверждает, что `supabase_admin` владеет ровно `0` объектов в `public`:
   ```text
   Objects in public schema owned by supabase_admin: 0
   SUCCESS: Non-superuser model verified! Studio operates without superuser privileges.
   ```

### Безопасность цепочки поставок CI/CD и Governance (GitHub Free / Public)
Конвейеры задают `permissions: {}` на верхнем уровне, раннеры `ubuntu-24.04`, явный `timeout-minutes`, закрепление по 40-символьному SHA (Actions и `.pre-commit-config.yaml`), `persist-credentials: false`, передачу выражений через `env:`, раздельные job загрузки SARIF с защитой от fork PR, `actions/dependency-review-action`, офлайн-проверку `zizmor` (`make zizmor`), CodeQL (`codeql.yml`) и еженедельный мониторинг CLI-пинов (`pin-monitor.yml`). Декларативные Rulesets и политики среды `release` хранятся в `governance/` (просмотр: `make governance-dry-run`; применение: `bash governance/apply-governance.sh --apply`). Релизы запускаются подписанными человеком аннотированными тегами `v*`, формируют `SHA256SUMS` и SPDX SBOM (`<= 16 MiB`), выпускают аттестации артефактов и публикуются через черновик (draft-first immutable releases):
```bash
gh release verify vX.Y.Z
gh release verify-asset vX.Y.Z ./supabase-stack-vX.Y.Z.tar.gz
gh attestation verify ./supabase-stack-vX.Y.Z.tar.gz \
  --repo "winvai-group/supabase-stack" \
  --signer-workflow "winvai-group/supabase-stack/.github/workflows/release.yml" \
  --source-ref "refs/tags/vX.Y.Z" \
  --deny-self-hosted-runners
```

---

## 14. Кастомные шаблоны email

Адаптивные фирменные HTML-шаблоны раздаются внутренним сервером Nginx (`http://nginx:8088/email-templates/`) и подключены к переменным почтового сервиса GoTrue:
- **Подтверждение почты**: `confirmation.html`
- **Восстановление пароля**: `recovery.html`
- **Вход по волшебной ссылке**: `magic_link.html`
- **Приглашение пользователя**: `invite.html`
- **Смена адреса email**: `email_change.html`

---

## 15. Протокол S3 (S3 Gateway, SigV4)

Хранилище Supabase Storage предоставляет S3-совместимый протокольный шлюз по пути `/storage/v1/s3` с аутентификацией AWS SigV4.

Пример настройки AWS CLI:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://<DEV_DOMAIN>/storage/v1/s3 s3 ls
```

---

## 16. Локальное кэширование и оптимизация производительности

Для предотвращения блокировок по лимитам внешних сервисов и ускорения циклов локальной разработки в `supabase-stack` реализовано кэширование SSL-сертификатов и образов Docker. Обе директории кэша исключены из системы контроля версий (`.gitignore`).

### 1. Кэширование сертификатов SSL (Stage & Prod)
Let's Encrypt ограничивает выпуск одинаковых сертификатов до 5 штук в неделю на домен. При частых пересозданиях тестовых сред этот лимит может заблокировать выпуск на 7 дней.

Оркестратор автоматически сохраняет выпущенные сертификаты, учетные записи ACME и ключи из тома `supabase_nginx_letsencrypt` в каталог `cache/certs/<env>/`:

- **Автоматическое восстановление**: При `setup`, если для целевого домена обнаружен валидный кэш, он распаковывается в том до старта Nginx, полностью исключая запросы к Let's Encrypt.
- **Автоматический бэкап**: После успешного развёртывания новые сертификаты автоматически сохраняются в локальный кэш.
- **Команды управления**:
  ```bash
  # Проверить статус кэша сертификатов и дату истечения
  ./bin/supabase-stack -e stage cert-status

  # Принудительно сохранить сертификаты с сервера в кэш
  ./bin/supabase-stack -e stage -j backup-certs

  # Восстановить сертификаты из кэша в том на сервере
  ./bin/supabase-stack -e stage -j restore-certs

  # Пропустить кэш и принудительно выпустить новый сертификат
  ./bin/supabase-stack -e stage -j setup --force-renewal
  ```

### 2. Кэширование образов контейнеров (Dev)
Загрузка полного стека из 14 контейнеров (~3.5 ГБ) из публичных реестров при каждом тестировании занимает много времени.

`supabase-stack` передает образы через потоковый SSH между Docker и локальным каталогом `cache/images/`:

- **Быстрое развёртывание на dev**: При `setup` на окружении `dev` найденные в `cache/images/` образы загружаются в демон Docker через SSH за считанные секунды.
- **Управление кэшем образов**:
  ```bash
  # Проверить статус кэша образов и манифест
  ./bin/supabase-stack -e dev image-status

  # Сохранить образы с dev-машины в локальный кэш
  ./bin/supabase-stack -e dev cache-images

  # Загрузить закэшированные образы на dev-машину
  ./bin/supabase-stack -e dev load-images

  # Скачать свежие образы из реестра и обновить локальный кэш
  ./bin/supabase-stack -e dev update-images

  # Развернуть стек на dev с одновременным обновлением кэша
  ./bin/supabase-stack -e dev setup --update-images

  # Развернуть стек на dev без использования кэша образов
  ./bin/supabase-stack -e dev setup --skip-image-cache
  ```

---

## 17. Английская версия

- Документация на английском языке: [README.md](README.md)
