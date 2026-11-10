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
12. [Подготовка, развёртывание сервиса на все машины и настройка Telegram-бота](#12-подготовка-развёртывание-сервиса-на-все-машины-и-настройка-telegram-бота)
    - [Архитектура и топология мульти-хостового кластера](#архитектура-и-топология-мульти-хостового-кластера)
    - [Шаг 1: Конфигурация (`config/supabase-stack.conf`)](#шаг-1-конфигурация-configsupabase-stackconf)
    - [Шаг 2: Предварительная проверка внешних зеркал](#шаг-2-предварительная-проверка-внешних-зеркал)
    - [Шаг 3: Проверка доступности и очистка known_hosts](#шаг-3-проверка-доступности-и-очистка-known_hosts)
    - [Шаг 4: Усиление безопасности хостов (все машины)](#шаг-4-усиление-безопасности-хостов-все-машины)
    - [Шаг 5: Проверка доставки уведомлений сторожевых демонов](#шаг-5-проверка-доставки-уведомлений-сторожевых-демонов)
    - [Шаг 6: Развёртывание стека Supabase (Dev, Stage, Prod)](#шаг-6-развёртывание-стека-supabase-dev-stage-prod)
    - [Шаг 7: Развёртывание и запуск интерактивного Telegram-бота](#шаг-7-развёртывание-и-запуск-интерактивного-telegram-бота)
    - [Шаг 8: Сквозная проверка работоспособности и аудит безопасности](#шаг-8-сквозная-проверка-работоспособности-и-аудит-безопасности)
13. [Безопасность: удаление прав суперпользователя](#13-безопасность-удаление-прав-суперпользователя)
14. [Кастомные шаблоны email](#14-кастомные-шаблоны-email)
15. [Протокол S3 (S3 Gateway, SigV4)](#15-протокол-s3-s3-gateway-sigv4)
16. [Локальное кэширование и оптимизация производительности](#16-локальное-кэширование-и-оптимизация-производительности)
17. [Автоматизированное тестирование](#17-автоматизированное-тестирование)
18. [Английская версия](#18-английская-версия)

---

## 1. Обзор проекта

Supabase Stack предоставляет автоматизированный и воспроизводимый процесс развёртывания официального стека Supabase Docker. Проект строго соблюдает **неизменяемость вендорных исходников** (`supabase-master/docker/*`) и управляет всеми этапами жизненного цикла через единый CLI-оркестратор и файл конфигурации.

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
- **Полная поддержка всех рабочих флагов**: CLI-оркестратор поддерживает абсолютно все флаги оригинальных вендорных скриптов (`run.sh`, `setup.sh`, `update.sh`, `reset.sh`, `utils/*.sh`), а также специализированные флаги безопасности, кэширования, Jump-хоста и интеграции с Windows 11.
- **Автономный Watchdog и мульти-хостовый Telegram-бот**:
  - На **каждом** сервере кластера (`dev`, `stage`, `prod`) работает автономный демон `supabase-watchdog.service` под непривилегированным пользователем `tg-monitor`, отправляющий прямые HTTPS POST алерты в Telegram при превышении порогов CPU (> 90%), RAM (> 90%), диска (> 85%) или падении контейнеров (с детализацией top-процессов).
  - На dev-машине (или раннере) разворачивается интерактивный мульти-хостовый бот `supabase-tg-bot.service` на базе `python-telegram-bot` (v21+), предоставляющий кнопки управления кластером (`/status`, `/containers`, `/restart`, `/reboot`, `/fail2ban`, `/logs`).
- **Кэширование сертификатов Let's Encrypt (Stage & Prod)**: Автоматическое сохранение сертификатов, учетных записей ACME и параметров DH в локальном каталоге `cache/certs/` (в `.gitignore`). Предотвращает исчерпание лимитов Let's Encrypt при повторных развёртываниях.
- **Кэширование образов контейнеров (Dev)**: Потоковая передача архивов образов (`cache/images/*.tar`) через SSH для ускорения тестирования чистых установок без повторной загрузки из интернета.
- **Интеграция со Studio из Windows 11**: Утилиты для автоматического обновления `hosts` (`C:\Windows\System32\drivers\etc\hosts`) с созданием резервных копий и экспорт корневого сертификата Dev Root CA для браузеров.
- **Управление учетными данными Studio**: Команда и флаг `-s, --studio-credentials` для мгновенного получения URL, логина и пароля Studio.
- **Единый конфигурационный файл**: Все параметры окружений, IP-адреса, домены, SSH-порты, ключи и настройки Telegram настраиваются в `config/supabase-stack.conf`.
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
│   ├── ssl.sh                    # Генератор сертификатов OpenSSL SAN и управление Let's Encrypt
│   ├── templates.sh              # Развертывание HTML-шаблонов писем и настройка GoTrue
│   ├── superuser.sh              # Лишение Studio прав суперпользователя и перенос схемы public
│   ├── mask.sh                   # Фильтр потока для маскирования секретов и паролей в консоли
│   ├── mcp.sh                    # Политики RBAC и оркестрация SSH-туннелей Model Context Protocol
│   ├── upstream.sh               # Диспетчер оригинальных скриптов Docker и их флагов
│   ├── studio.sh                 # Извлечение учетных данных Studio и настройка доступа Windows 11
│   ├── deploy.sh                 # Подготовка хоста, синхронизация и запуск стека
│   ├── verify.sh                 # Сквозное автоматизированное тестирование всех сервисов
│   ├── hosts.sh                  # Помощник настройки /etc/hosts и hosts в Windows 11
│   ├── cache_certs.sh            # Управление локальным кэшем сертификатов SSL (Stage и Prod)
│   ├── cache_images.sh           # Управление локальным кэшем образов контейнеров (Dev)
│   ├── users_sec.sh              # Контроль политик пользователей и прав sudo
│   ├── sshd_sec.sh               # Усиление демона SSH и миграция на порт 22222
│   ├── firewall_sec.sh           # Автономный 3-портовый файрвол и изоляция DOCKER-USER
│   ├── monitoring_sec.sh         # Настройка мониторинга VictoriaMetrics
│   ├── telegram_sec.sh           # Установка сторожевого демона и мульти-хостового Telegram-бота
│   ├── telegram_deploy.sh        # Сборка окружения и развертывание сервиса Telegram-бота
│   ├── harden.sh                 # Главный оркестратор усиления безопасности хоста
│   └── preflight.sh              # Проверка внешних зеркал и сетевой доступности
├── .githooks/                    # Git-хуки жизненного цикла
│   └── pre-commit                # Автоматический pre-commit гейт (аудит секретов и синхронизация документации)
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
│   │   └── lifecycle-hooks-safety.md
│   ├── skills/                   # Повторно используемые рабочие процессы (скиллы)
│   │   ├── deploy-environment/   # Развертывание и провижининг
│   │   ├── verify-stack/         # Сквозная проверка и тесты здоровья
│   │   ├── manage-secrets/       # Генерация, маскирование и ротация секретов
│   │   ├── studio-windows-access/# Интеграция с браузером Windows 11 и hosts
│   │   ├── server-hardening/     # Автономное усиление безопасности хоста
│   │   └── secure-mcp/           # Безопасный туннель и конфигурация MCP
│   ├── agents/                   # Специализированные субагенты
│   ├── hooks.json                # Обработчики событий жизненного цикла
│   ├── mcp_config.json           # Определение серверов Model Context Protocol
│   ├── scripts/                  # Скрипты аудита и валидации
│   │   ├── audit-secrets.sh      # Аудит отсутствия секретов и операционных литералов
│   │   ├── check-readme-sync.sh  # Проверка синхронизации документации
│   │   ├── post-tool-audit.sh    # Обработчик PostToolUse проверки
│   │   └── pre-tool-audit.sh     # Обработчик PreToolUse гейта безопасности
│   └── plugins/                  # Плагины рабочей области
├── cache/                        # Локальное хранилище кэша сертификатов и образов
│   ├── certs/                    # Архивы Let's Encrypt (stage, prod)
│   └── images/                   # Архивы образов контейнеров (*.tar) и манифест
├── config/
│   ├── supabase-stack.conf.example # Пример безопасной конфигурации
│   ├── supabase-stack.conf       # Активная конфигурация (в .gitignore)
│   └── dev-root-ca.crt           # Корневой сертификат Dev CA для Windows 11
├── docs/                         # Техническая документация проекта
│   ├── README.md                 # Каталог документации
│   ├── architecture.md           # Архитектура и модель безопасности
│   ├── production-guide.md       # Руководство по эксплуатации в Production
│   ├── plan.md                   # Архитектурный план
│   └── walkthrough.md            # Отчеты о тестировании и верификации
├── overlays/
│   └── docker-compose.custom.yml # Оверлей Compose для шаблонов email и dev SSL
├── scripts/                      # Скрипты автоматизации для Windows 11
│   ├── Manage-HostsFile.ps1      # Управление файлом hosts с бэкапом и восстановлением
│   ├── Start-McpTunnel.ps1       # Оркестратор защищенного MCP SSH-туннеля для Windows 11
│   └── Modules/HostsManager/     # Модуль PowerShell (PSM1 / PSD1)
├── services/                     # Фоновые службы и демоны
│   ├── supabase-exporter.sh      # Экспортер метрик контейнеров Supabase в Prometheus
│   ├── supabase-watchdog.py      # Автономный сторожевой демон мониторинга хоста
│   ├── supabase-tg-bot.py        # Мульти-хостовый интерактивный Telegram-бот
│   └── tg_bot/                   # Модульный пакет логики Telegram-бота
│       ├── cache.py              # Фоновый воркер телеметрии
│       ├── config.py             # Загрузка токенов и ID владельца
│       ├── containers.py         # Команды инспекции контейнеров
│       ├── executor.py           # Обертка удаленного выполнения через SSH
│       ├── fail2ban.py           # Мониторинг защиты от подбора паролей
│       ├── logs.py               # Чтение логов безопасности
│       ├── probe.py              # Опрос метрик хостов
│       ├── reboot.py             # Диалоги безопасного ребута хоста и стека
│       ├── router.py             # Интерактивный роутер колбэков и меню
│       ├── status.py             # Отображение сводки здоровья кластера
│       └── utils.py              # Форматирование сообщений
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
│   ├── test_modules.sh           # Тесты модулей ядра стека
│   ├── test_harden.sh            # Тесты усиления безопасности и мониторинга
│   ├── test_agents.sh            # Тесты каталога кастомизаций Antigravity
│   ├── test_preflight.sh         # Тесты констант и проверки зеркал
│   ├── test_mcp.sh               # Модульные тесты Model Context Protocol (MCP)
│   ├── test_ssh.sh               # Тесты SSH, SCP и Jump-хоста
│   ├── test_readme_sync.sh       # Тесты синхронизации документации
│   ├── coverage_analyzer.py      # Анализатор покрытия кода и неиспользуемых функций
│   └── run_all.sh                # Главный скрипт запуска всей тестовой сюиты
├── supabase-master/              # Официальный репозиторий Supabase (read-only)
│   └── docker/                   # Вендорные файлы Compose и утилиты
├── supabase-stack.sh             # Символическая ссылка на bin/supabase-stack
├── .gitignore                    # Защита конфиденциальных данных от коммита
├── .gitattributes                # Фиксация окончаний строк LF
├── README.md                     # Документация на английском языке
└── README_RU.md                  # Полная документация на русском языке
```

---

## 4. Поддерживаемые операционные системы и требования

### Поддерживаемые серверные ОС
Любой современный дистрибутив Linux с поддержкой systemd и Docker Engine:
- **Семейство Debian / Ubuntu**: Debian 11+, актуальные релизы Ubuntu LTS и др.
- **Семейство RHEL / Fedora**: RHEL 8+, CentOS Stream, Rocky Linux, AlmaLinux, Fedora и др.
- **Другие дистрибутивы**: Любой POSIX-совместимый Linux с systemd и Docker Engine.

### Зависимости на рабочей машине
- `bash` (v4.4+)
- `ssh`, `scp` (клиент OpenSSH)
- `curl`, `jq`
- `openssl` (v1.1+)

---

## 5. Единая конфигурация (`config/supabase-stack.conf`)

1. Создайте рабочий файл конфигурации на основе шаблона:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   chmod 600 config/supabase-stack.conf
   ```
2. Укажите параметры серверов, домены, учетные данные и настройки Telegram в `config/supabase-stack.conf`:

```ini
# Глобальные параметры стека
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"
STACK_ENABLE_CUSTOM_EMAIL="true"

# Профиль усиления безопасности
SERVER_PROFILE="standalone"
SSH_PUBLIC_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5... user@workstation"

# Комплекс мониторинга и Telegram-сторож
MONITORING_ENGINE="victoriametrics"
VICTORIAMETRICS_RETENTION="1m"
VICTORIA_METRICS_URL="http://127.0.0.1:8428"
TELEGRAM_BOT_TOKEN="123456789:ABCdefGHIjklMNOpqrsTUVwxyz"
TELEGRAM_OWNER_ID="123456789"
ALERT_CPU_THRESHOLD="90.0"
ALERT_RAM_THRESHOLD="90.0"
ALERT_DISK_THRESHOLD="85.0"
ALERT_CHECK_INTERVAL="30"
ALERT_COOLDOWN_SEC="900"
TELEGRAM_BOT_RUNNER="dev"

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
DEV_SSH_DEFAULT_PORT="22"
DEV_SSH_CUSTOM_PORT="22222"
DEV_DEPLOYED="false"
DEV_USER="developer"
DEV_AUTH_METHOD="password"          # "password" | "key" | "both"
DEV_PASS="<DEV_PASSWORD>"
DEV_DOMAIN="<DEV_DOMAIN>"
DEV_SSL_MODE="self-signed"
DEV_CERTBOT_EMAIL="admin@<DEV_DOMAIN>"
DEV_SUDO_PASS="<DEV_PASSWORD>"

# Окружение Stage (облачный Staging VPS)
STAGE_HOST="<STAGE_HOST_IP>"
STAGE_SSH_DEFAULT_PORT="22"
STAGE_SSH_CUSTOM_PORT="22222"
STAGE_DEPLOYED="false"
STAGE_USER="root"
STAGE_AUTH_METHOD="password"
STAGE_PASS="<STAGE_PASSWORD>"
STAGE_DOMAIN="<STAGE_DOMAIN>"
STAGE_SSL_MODE="letsencrypt"
STAGE_CERTBOT_EMAIL="admin@<STAGE_DOMAIN>"
STAGE_SUDO_PASS=""

# Окружение Prod (облачный Production VPS)
PROD_HOST="<PROD_HOST_IP>"
PROD_SSH_DEFAULT_PORT="22"
PROD_SSH_CUSTOM_PORT="22222"
PROD_DEPLOYED="false"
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
| `--studio-credentials` | `-s` | Нет | Отобразить URL, логин и пароль Supabase Studio (может запускаться без команды) |
| `--help` | `-h` | Нет | Показать справку по командам и флагам |
| `--version` | `-v` | Нет | Вывести версию оркестратора (`v1.1.0`) |

---

### Команды развёртывания и жизненного цикла

#### `harden`
Выполняет 9-фазное комплексное усиление безопасности хоста: применяет оптимизацию ядра sysctl, создает непривилегированного пользователя доступа, переносит порт SSH на 22222, отключает root-доступ по SSH, настраивает 3-портовый файрвол (HTTP 80, HTTPS 443, SSH 22222) с изоляцией `DOCKER-USER`, разворачивает VictoriaMetrics TSDB & node_exporter и устанавливает автономного сторожа `supabase-watchdog.service`.
```bash
./bin/supabase-stack -e dev harden
./bin/supabase-stack -e stage -j harden
./bin/supabase-stack -e prod -j harden
```

#### `setup` (синоним: `init`)
Устанавливает пакеты ОС и Docker, синхронизирует проектные файлы, настраивает `.env`, генерирует сертификаты SSL, подключает оверлеи Compose, запускает контейнеры и переназначает права на схему БД.
- **Поддерживаемые флаги**:
  - `--harden`: Выполнить полное усиление безопасности сервера перед развёртыванием стека.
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
# Базовое развёртывание на dev с кэшированием образов
./bin/supabase-stack -e dev setup

# Развёртывание на stage через Jump-хост с предварительным усилением безопасности
./bin/supabase-stack -e stage setup --harden -j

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

### Проверка, сеть и вспомогательные утилиты

#### `check-urls`
Предварительная валидация внешних зеркал и точек загрузки (GPG-репозитории Docker, архив AWS CLI v2, релизы VictoriaMetrics, API Telegram Bot, репозиторий Supabase на GitHub).
```bash
./bin/supabase-stack check-urls
```

#### `check-connection`
Проверяет сетевую доступность и SSH-аутентификацию с интеллектуальным перебором портов (проверяет настроенный порт, стандартный порт 22 и защищенный порт 22222).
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

#### `verify`
Запускает полный цикл сквозных проверок здоровья: статус контейнеров, авторизованный доступ к Studio по HTTPS, GoTrue Auth `/health`, PostgREST `/rest/v1/`, S3 Gateway `/storage/v1/s3` с проверкой SigV4, Logflare analytics `/health`, Vector collector `/health`, доступность кастомных шаблонов писем, владение объектами базы данных и изоляцию Studio MCP Server (проверяет, что внешний доступ по WAN возвращает 403 Forbidden, а локальный loopback отвечает при включенном режиме).
```bash
./bin/supabase-stack -e dev verify
./bin/supabase-stack -e stage -j verify
./bin/supabase-stack -e prod -j verify
```

#### `mcp-tunnel` / `mcp-tunnel-stop` / `mcp-config` / `mcp-status`
Управление защищённым подключением к Model Context Protocol через зашифрованный SSH-туннель в соответствии с официальным стандартом Supabase:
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

Для рабочих станций под управлением Windows 11 предусмотрен скрипт PowerShell [`scripts/Start-McpTunnel.ps1`](file:///home/antigravity/antigtavity-projects/supabase-stack/scripts/Start-McpTunnel.ps1):
```powershell
# Интерактивный туннель к dev-окружению
.\scripts\Start-McpTunnel.ps1 -Environment dev

# Фоновый туннель к staging VPS
.\scripts\Start-McpTunnel.ps1 -Environment stage -Background

# Остановка активного туннеля на порту 8000
.\scripts\Start-McpTunnel.ps1 -Stop -LocalPort 8000
```

#### `security-check`
Проверяет контур безопасности хоста: активные прослушиваемые внешние порты, цепочки правил netfilter/iptables, список интерактивных пользователей и статус демонов VictoriaMetrics и сторожа.
```bash
./bin/supabase-stack -e dev security-check
./bin/supabase-stack -e stage -j security-check
./bin/supabase-stack -e prod -j security-check
```

#### `reboot [options]`
Выполняет корректную перезагрузку целевого хоста. При указании флага `--wait` (`-w`) ожидает завершения перезагрузки, восстановления сетевого подключения и возврата аптайма хоста.
- **Поддерживаемые флаги**:
  - `-w`, `--wait`: Ожидать восстановления доступности хоста по SSH.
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

### Управление Telegram-ботом и сторожевыми демонами

#### `tg-bot <subcommand>`
Управляет автономными сторожевыми демонами и интерактивным мульти-хостовым Telegram-ботом.
- **Поддерживаемые подкоманды**:
  - `deploy`: Упаковывает код бота (`services/supabase-tg-bot.py`, `services/tg_bot/`, `config/supabase-stack.conf`), переносит на dev-хост, создает виртуальное окружение Python, устанавливает библиотеки (`python-telegram-bot>=21.0`, `httpx>=0.27.0`), регистрирует и активирует службу systemd `supabase-tg-bot.service`.
  - `start`: Запускает службу Telegram-бота на dev-хосте.
  - `stop`: Останавливает службу Telegram-бота.
  - `restart`: Перезапускает службу Telegram-бота.
  - `status`: Проверяет статус работы службы Telegram-бота.
  - `test`: Отправляет тестовое диагностическое уведомление администратору в Telegram (`TELEGRAM_OWNER_ID`) через официальный API Telegram Bot.

```bash
# Развернуть интерактивного бота на dev-хосте
./bin/supabase-stack tg-bot deploy

# Запустить или перезапустить службу бота
./bin/supabase-stack tg-bot start
./bin/supabase-stack tg-bot restart

# Проверить статус службы
./bin/supabase-stack tg-bot status

# Отправить тестовое уведомление владельцу бота
./bin/supabase-stack -e dev tg-bot test
./bin/supabase-stack -e stage -j tg-bot test
./bin/supabase-stack -e prod -j tg-bot test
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

## 12. Подготовка, развёртывание сервиса на все машины и настройка Telegram-бота

Данный раздел содержит полный, воспроизводимый порядок команд для подготовки операционной системы, усиления безопасности, развёртывания стека Supabase на **все три машины** (**Dev**, **Stage**, **Prod**) и запуска автономных сторожевых демонов и интерактивного Telegram-бота.

### Архитектура и топология мульти-хостового кластера

```
                  ┌──────────────────────────────────────────────┐
                  │         Рабочая станция инженера             │
                  │              (./bin/supabase-stack)          │
                  └──────────────┬───────────────────────────────┘
                                 │
           ┌─────────────────────┼─────────────────────┐
           │ (Прямой SSH)        │ (SSH через Бастион) │ (SSH через Бастион)
           ▼                     ▼                     ▼
┌──────────────────────┐ ┌──────────────────────┐ ┌──────────────────────┐
│       DEV HOST       │ │      STAGE HOST      │ │      PROD HOST       │
│  (VMware / Linux)    │ │   (Облачный VPS #1)  │ │   (Облачный VPS #2)  │
├──────────────────────┤ ├──────────────────────┤ ├──────────────────────┤
│ • Supabase Stack     │ │ • Supabase Stack     │ │ • Supabase Stack     │
│ • VictoriaMetrics    │ │ • VictoriaMetrics    │ │ • VictoriaMetrics    │
│ • Служба Watchdog    │ │ • Служба Watchdog    │ │ • Служба Watchdog    │
│ • Мульти-хост TG-бот │ │                      │ │                      │
│   (systemd-раннер)   │ │                      │ │                      │
└──────────┬───────────┘ └──────────┬───────────┘ └──────────┬───────────┘
           │                        │                        │
           │ (Исходящий HTTPS POST) │ (Исходящий HTTPS POST) │ (Исходящий HTTPS POST)
           ▼                        ▼                        ▼
┌────────────────────────────────────────────────────────────────────────┐
│                   Telegram Bot API (api.telegram.org)                  │
│                                   │                                    │
│                                   ▼                                    │
│               Устройство администратора (TELEGRAM_OWNER_ID)            │
└────────────────────────────────────────────────────────────────────────┘
```

1. **На каждом целевом сервере** (`dev`, `stage`, `prod`) работает автономная служба `supabase-watchdog.service`. Она локально опрашивает метрики системы (CPU, RAM, диск, здоровье контейнеров Docker, баны Fail2ban) и при авариях мгновенно отправляет тревожные оповещения с детализацией top-процессов напрямую в Telegram на ID владельца (`TELEGRAM_OWNER_ID`).
2. **На машине `dev`** (или указанном раннере) дополнительно разворачивается интерактивная служба мульти-хостового бота `supabase-tg-bot.service`. Бот опрашивает все серверы кластера и предоставляет интерактивные кнопки управления в Telegram (`/status`, `/containers`, `/restart`, `/reboot`, `/fail2ban`, `/logs`).

---

### Шаг 1: Конфигурация (`config/supabase-stack.conf`)

Убедитесь, что файл `config/supabase-stack.conf` заполнен актуальными параметрами:
- `TELEGRAM_BOT_TOKEN`: Токен бота, полученный у `@BotFather`.
- `TELEGRAM_OWNER_ID`: Числовой Telegram ID администратора (от `@userinfobot`).
- `TELEGRAM_BOT_RUNNER="dev"`: Хост, на котором будет запущен интерактивный бот.
- `USE_JUMP_HOST="true"` (или используйте флаг `-j` / `--jump`), если подключение к Stage и Prod требует проксирования через бастион.

---

### Шаг 2: Предварительная проверка внешних зеркал

Перед внесением изменений убедитесь в доступности upstream-репозиториев и внешних API:
```bash
./bin/supabase-stack check-urls
```

---

### Шаг 3: Проверка доступности и очистка known_hosts

Точечно очистите старые отпечатки ключей от прошлых установок ОС и подтвердите соединение со всеми тремя машинами:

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

### Шаг 4: Усиление безопасности хостов (все машины)

Выполните процедуру hardening для всех трех серверов. Оркестратор:
- Оптимизирует параметры ядра sysctl (`net.ipv4.ip_forward=1`, `tcp_syncookies=1`, лимиты inotify).
- Создает непривилегированного пользователя доступа и запрещает прямой вход root по SSH.
- Переносит порт SSH на `22222`.
- Устанавливает автономный файрвол с 3 открытыми портами (HTTP 80, HTTPS 443, SSH 22222) и изоляцией `DOCKER-USER`.
- Устанавливает VictoriaMetrics TSDB (`http://127.0.0.1:8428`), node_exporter и таймер сбора метрик Supabase.
- Устанавливает и запускает автономный сторожевой демон `supabase-watchdog.service`.

Выполните на всех узлах:
```bash
# Усиление безопасности Dev-хоста
./bin/supabase-stack -e dev harden

# Усиление безопасности Staging VPS (через Jump-хост)
./bin/supabase-stack -e stage -j harden

# Усиление безопасности Production VPS (через Jump-хост)
./bin/supabase-stack -e prod -j harden
```

*(Примечание: Флаг `--harden` также можно передать прямо в команду `setup`).*

---

### Шаг 5: Проверка доставки уведомлений сторожевых демонов

Отправьте тестовое оповещение с каждого сервера для проверки исходящей маршрутизации к API Telegram:
```bash
# Тест с Dev-машины
./bin/supabase-stack -e dev tg-bot test

# Тест со Staging VPS
./bin/supabase-stack -e stage -j tg-bot test

# Тест с Production VPS
./bin/supabase-stack -e prod -j tg-bot test
```
*Убедитесь, что в Telegram пришли сообщения с каждого сервера с указанием имени хоста, окружения и активного профиля безопасности.*

---

### Шаг 6: Развёртывание стека Supabase (Dev, Stage, Prod)

Разверните контейнеры стека, криптографические ключи, сертификаты SSL и права доступа к базе данных:

#### А. Окружение Dev (`dev`)
```bash
# Развёртывание стека (подготовка, генерация ключей, OpenSSL SAN SSL, запуск контейнеров)
./bin/supabase-stack -e dev setup

# Добавление сопоставления домена в /etc/hosts на рабочей станции
sudo ./bin/supabase-stack -e dev hosts --apply

# Экспорт Dev Root CA для добавления в доверенные сертификаты Windows 11
./bin/supabase-stack -e dev export-dev-ca

# Сквозная проверка работоспособности сервисов
./bin/supabase-stack -e dev verify

# Получение учетных данных Studio
./bin/supabase-stack -e dev --studio-credentials
```

#### Б. Окружение Staging (`stage`)
```bash
# Развёртывание через Jump-хост (автоматический Let's Encrypt SSL, оверлеи Compose)
./bin/supabase-stack -e stage -j setup

# Сквозная проверка работоспособности сервисов
./bin/supabase-stack -e stage -j verify

# Получение учетных данных Studio
./bin/supabase-stack -e stage -j --studio-credentials

# Резервное копирование выпущенных сертификатов Let's Encrypt в локальный кэш
./bin/supabase-stack -e stage -j backup-certs
```

#### В. Окружение Production (`prod`)
```bash
# Развёртывание стека на Production (Let's Encrypt SSL, non-superuser Studio, SMTP-релей)
./bin/supabase-stack -e prod -j setup

# Сквозная проверка работоспособности сервисов
./bin/supabase-stack -e prod -j verify

# Получение учетных данных Studio
./bin/supabase-stack -e prod -j --studio-credentials

# Резервное копирование выпущенных сертификатов Let's Encrypt в локальный кэш
./bin/supabase-stack -e prod -j backup-certs
```

---

### Шаг 7: Развёртывание и запуск интерактивного Telegram-бота

Разверните интерактивного мульти-хостового Telegram-бота на dev-хосте (или выделенном раннере):

```bash
# 1. Упаковка кода, перенос, создание venv, установка зависимостей и systemd-юнита
./bin/supabase-stack tg-bot deploy

# 2. Запуск службы интерактивного бота
./bin/supabase-stack tg-bot start

# 3. Проверка статуса службы
./bin/supabase-stack tg-bot status
```

#### Интерактивные команды в Telegram:
Откройте диалог с ботом в Telegram и используйте следующие команды:
- `/start` или `/help`: Открывает интерактивное меню и справку по командам.
- `/status`: Отображает реальное состояние **всех трех окружений** (`DEV`, `STAGE`, `PROD`): нагрузку CPU, занятость RAM, свободное место на диске и uptime.
- `/containers`: Инспектирует статус всех контейнеров Docker стека Supabase на всех хостах.
- `/restart`: Выводит меню с кнопками выбора хоста для перезапуска стека Supabase.
- `/reboot`: Безопасная перезагрузка операционной системы хоста с диалогом подтверждения.
- `/fail2ban`: Отображает статус защиты от атак и список заблокированных IP-адресов.
- `/logs`: Выводит последние записи журнала безопасности и событий SSH.

---

### Шаг 8: Сквозная проверка работоспособности и аудит безопасности

Выполните итоговый аудит контура безопасности на всех серверах кластера:

```bash
# Аудит Dev-машины
./bin/supabase-stack -e dev security-check

# Аудит Staging VPS
./bin/supabase-stack -e stage -j security-check

# Аудит Production VPS
./bin/supabase-stack -e prod -j security-check
```

Каждая проверка подтверждает:
1. Открыты только 3 легитимных внешних порта (HTTP 80, HTTPS 443, SSH 22222).
2. Политика iptables сбрасывает весь несанкционированный входящий трафик.
3. Службы VictoriaMetrics, node_exporter и `supabase-watchdog` находятся в активном состоянии.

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

## 17. Автоматизированное тестирование

Запуск полной тестовой сюиты, покрывающей разбор аргументов CLI, потоковое маскирование секретов, парсер конфигурации, генерацию сертификатов SSL, интеграцию с Docker Compose, сетевые подключения SSH, MCP-туннели и синхронизацию документации:
```bash
./tests/run_all.sh
```

### Аудит документации и отсутствие утечек секретов
Перед выполнением любого коммита (в особенности в ветку `develop`), выполните автоматизированную проверку:
```bash
# Проверка синхронизации документации и двуязычного паритета
bash .agents/scripts/check-readme-sync.sh --pre-commit

# Аудит репозитория на отсутствие жестко закодированных учетных данных и реальных IP-адресов
bash .agents/scripts/audit-secrets.sh
```

Git-хук `pre-commit` автоматически настроен в `.githooks/pre-commit` (`git config core.hooksPath .githooks`), гарантируя выполнение обеих проверок перед каждым коммитом. Для строго внутренних изменений без влияния на документацию коммит подтверждается через `DOCS_INTERNAL=1 git commit`.

---

## 18. Английская версия

- Документация на английском языке: [README.md](README.md)
