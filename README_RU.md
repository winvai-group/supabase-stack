# Supabase Stack - Сервис развёртывания и управления Self-Hosted Supabase

Готовый к промышленной эксплуатации модульный сервис для развёртывания и полного жизненного цикла Supabase на собственных серверах: локально (виртуальная или выделенная машина Linux), в облачном VPS, а также на Production-окружении.

---

## Оглавление
1. [Обзор проекта](#1-обзор-проекта)
2. [Архитектура и ключевые особенности](#2-архитектура-и-ключевые-особенности)
3. [Структура репозитория](#3-структура-репозитория)
4. [Поддерживаемые операционные системы](#4-поддерживаемые-операционные-системы)
5. [Единая конфигурация](#5-единая-конфигурация)
6. [Централизованный Jump-хост / Bastion Gateway](#6-централизованный-jump-хост--bastion-gateway)
7. [Автоматическое безопасное обновление SSH known_hosts](#7-автоматическое-безопасное-обновление-ssh-known_hosts)
8. [Справочник команд CLI и флагов оригинальных скриптов](#8-справочник-команд-cli-и-флагов-оригинальных-скриптов)
9. [Маскирование секретов в терминале](#9-маскирование-секретов-в-терминале)
10. [Доступ к Supabase Studio из браузера Windows 11](#10-доступ-к-supabase-studio-из-браузера-windows-11)
11. [Получение логина и пароля Studio](#11-получение-логина-и-пароля-studio)
12. [Пошаговое руководство по ручной подготовке и развёртыванию серверов](#12-пошаговое-руководство-по-ручной-подготовке-и-развёртыванию-серверов)
    - [Фаза 1: Подготовка ОС и установка Docker](#фаза-1-подготовка-ос-и-установка-docker)
    - [Фаза 2: Усиление безопасности и 3-портовый файрвол (изоляция DOCKER-USER)](#фаза-2-усиление-безопасности-и-3-портовый-файрвол-изоляция-docker-user)
    - [Фаза 3: Структура каталогов и неизменяемые исходники](#фаза-3-структура-каталогов-и-неизменяемые-исходники)
    - [Фаза 4: Настройка сертификатов SSL/TLS (Dev, Stage, Prod)](#фаза-4-настройка-сертификатов-ssltls-dev-stage-prod)
    - [Фаза 5: Переменные окружения и генерация секретов (.env)](#фаза-5-переменные-окружения-и-генерация-секретов-env)
    - [Фаза 6: Запуск стека Docker Compose](#фаза-6-запуск-стека-docker-compose)
    - [Фаза 7: Перенос прав на схему базы данных](#фаза-7-перенос-прав-на-схему-базы-данных)
    - [Фаза 8: Развертывание мониторинга и Telegram-сторожа](#фаза-8-развертывание-мониторинга-и-telegram-сторожа)
13. [Автоматизированное развёртывание через CLI (Dev, Stage, Prod)](#13-автоматизированное-развёртывание-через-cli-dev-stage-prod)
14. [Безопасность: удаление прав суперпользователя](#14-безопасность-удаление-прав-суперпользователя)
15. [Кастомные шаблоны email](#15-кастомные-шаблоны-email)
16. [Протокол S3 (S3 Gateway)](#16-протокол-s3-s3-gateway)
17. [Локальное кэширование и оптимизация](#17-локальное-кэширование-и-оптимизация)
18. [Тестирование и проверка](#18-тестирование-и-проверка)
19. [Английская версия](#19-английская-версия)

---

## 1. Обзор проекта

Supabase Stack предоставляет автоматизированный и воспроизводимый процесс развёртывания официального стека Supabase Docker. Проект строго соблюдает неизменяемость оригинальных файлов поставщика (`supabase-master/docker/*`) и управляет сервисами через систему Docker Compose overlays (`COMPOSE_FILE`) и конфигурационный файл.

### Сводка по окружениям
| Окружение | Хост / Инфраструктура | Домен | SSL / TLS сертификат | Шлюз API |
|:---|:---|:---|:---|:---|
| **dev** | Локальная машина / VM | Задаётся в `supabase-stack.conf` (напр. `<DEV_DOMAIN>`) | Самоподписанный SAN (OpenSSL Local CA) | Envoy (8000) через Nginx (443) |
| **stage** | Облачный VPS (Staging) | Задается в `supabase-stack.conf` | Let's Encrypt (автоматический ACME HTTP-01) | Envoy (8000) через Nginx (443) |
| **prod** | Облачный VPS (Production) | Задается в `supabase-stack.conf` | Let's Encrypt (автоматический ACME HTTP-01) | Envoy (8000) через Nginx (443) |

---

## 2. Архитектура и ключевые особенности

- **Неприкосновенность оригинальных скриптов**: Исходные файлы в `supabase-master/docker/*` остаются на 100% неизменными. Все расширения подключаются на уровне слоёв Docker Compose и модульных скриптов проекта.
- **Полное маскирование секретов в консоли**: При развертывании (`setup`) и генерации ключей (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`) все пароли, секреты JWT и токены автоматически маскируются шаблоном `**************** [MASKED]` без модификации файлов вендора.
- **Поддержка всех оригинальных флагов**: Утилита `supabase-stack` полностью поддерживает все команды и флаги оригинальных скриптов Supabase:
  - `run.sh`: `start`, `stop`, `restart`, `recreate`, `--except`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`.
  - `setup.sh`: `--skip-deps`, `--with-aws`, `-p|--project-dir`, `--ref`, `--head`, `-y|--yes`.
  - `update.sh`: `--dry-run`, `--to`, `--from`, `-y|--yes`.
  - `reset.sh`: `-y`.
  - `utils/generate-keys.sh`: `--update-env`, `--unmask`.
  - `utils/add-new-auth-keys.sh`: `--update-env`, `--unmask`.
  - `utils/rotate-new-api-keys.sh`: `--update-env`, `--unmask`.
  - `utils/upgrade-pg17.sh`: `--yes`.
  - `utils/db-passwd.sh`, `utils/reassign-owner.sh`.
- **Локальное кэширование сертификатов (Stage и Prod)**: Автоматическое резервное копирование и восстановление сертификатов Let's Encrypt (в исключённом из git каталоге `cache/certs/`), защищающее от превышения лимитов ACME (`too many certificates issued`) при частых тестовых развёртываниях.
- **Локальное кэширование контейнерных образов (Dev)**: Автоматическое сохранение и прямая потоковая загрузка образов стека (~3.5 ГБ) по SSH (в каталоге `cache/images/`), ускоряющая повторное развёртывание на чистой машине с возможностью обновления (`--update-images`).
- **Интеграция с Windows 11**: Встроенные помощники настройки сопоставления доменов в `C:\Windows\System32\drivers\etc\hosts` и экспорт корневого сертификата Dev Root CA для браузеров Windows.
- **Быстрый вывод учётных данных Studio**: Специальный флаг (`-s, --studio-credentials`) и команда (`studio-credentials`) для отображения URL, логина и пароля Studio.
- **Единый файл конфигурации**: Все параметры (IP, порты, учётные записи SSH, параметры Jump-хоста, домены, SMTP) задаются в `config/supabase-stack.conf`.
- **Nginx HTTPS из коробки**: Защищённый обратный прокси с автоматическим получением сертификатов Let's Encrypt для внешних доменов и криптографически надёжным OpenSSL SAN для локальной разработки.
- **Модель без суперпользователя**: Studio и Meta переведены на учётную запись `postgres`, а все объекты схемы `public` переназначаются скриптом миграции.
- **Кастомные шаблоны писем**: Современные адаптивные HTML-шаблоны для подтверждения почты, восстановления пароля, входа по волшебной ссылке и приглашений.
- **Интеграция S3**: Полноценный эндпоинт `/storage/v1/s3` с поддержкой ключей SigV4 и совместимостью с AWS CLI и SDK.
- **Аналитика Studio**: Предварительно настроенные Logflare и Vector для сбора логов и аналитики в Logs Explorer.
- **Поддержка Model Context Protocol (MCP)**: Конечная точка Supabase Studio MCP (`/mcp`) доступна по HTTPS для интеграции с AI-ассистентами (Antigravity, Cursor, Windsurf) с автоматической разблокировкой в Envoy RBAC и настройкой прав роли чтения.

---

## 3. Структура репозитория

```text
supabase-stack/
├── bin/
│   └── supabase-stack            # Главный исполняемый оркестратор CLI (< 300 строк)
├── lib/
│   ├── common.sh                 # Общие функции, логгер, бэкапы с миллисекундами, таймауты
│   ├── config.sh                 # Парсер конфигурации и переключатель профилей окружений
│   ├── ssh.sh                    # Обертка SSH/SCP с askpass и поддержкой jump-хоста
│   ├── docker.sh                 # Диспетчер Docker Compose и команд run.sh
│   ├── ssl.sh                    # Генератор сертификатов OpenSSL SAN и управление Let's Encrypt
│   ├── templates.sh              # Развертывание HTML-шаблонов писем и настройка GoTrue
│   ├── superuser.sh              # Лишение Studio прав суперпользователя и перенос схемы public
│   ├── mask.sh                   # Фильтр потока для маскирования секретов и паролей в консоли
│   ├── upstream.sh               # Диспетчер оригинальных скриптов Docker и их флагов
│   ├── studio.sh                 # Извлечение учетных данных Studio и настройка доступа Windows 11
│   ├── deploy.sh                 # Подготовка хоста, синхронизация и запуск стека
│   ├── verify.sh                 # Сквозное автоматизированное тестирование всех сервисов
│   ├── hosts.sh                  # Помощник настройки /etc/hosts и hosts в Windows 11
│   ├── cache_certs.sh            # Управление локальным кэшем сертификатов SSL (Stage и Prod)
│   ├── cache_images.sh           # Управление локальным кэшем образов контейнеров (Dev)
│   ├── harden.sh                 # Оркестратор усиления безопасности хоста
│   ├── sshd_sec.sh               # Усиление демона SSH и миграция на порт 22222
│   ├── firewall_sec.sh           # Автономный 3-портовый файрвол и изоляция DOCKER-USER
│   ├── monitoring_sec.sh         # Настройка мониторинга VictoriaMetrics
│   ├── telegram_sec.sh           # Установка мульти-хостового сторожевого Telegram-бота
│   └── users_sec.sh              # Контроль политик пользователей и прав sudo
├── AGENTS.md                     # Операционные стандарты и инварианты агентов Antigravity
├── .agents/                      # Каталог кастомизаций Antigravity
│   ├── AGENTS.md                 # Правила каталога кастомизаций
│   ├── rules/                    # Модульные правила-ограничения (always_on / model_decision)
│   │   ├── upstream-invariance.md
│   │   ├── zero-hardcoded-config.md
│   │   ├── anti-hang-timeouts.md
│   │   ├── backup-invariant.md
│   │   ├── modular-architecture.md
│   │   ├── secret-masking.md
│   │   ├── network-routing.md
│   │   ├── studio-security.md
│   │   └── multi-distro-support.md
│   ├── skills/                   # Повторно используемые рабочие процессы (скиллы)
│   │   ├── deploy-environment/   # Развертывание и синхронизация окружений
│   │   ├── verify-stack/         # Проверка работоспособности и эндпоинтов
│   │   ├── manage-secrets/       # Генерация, маскирование и ротация ключей
│   │   ├── studio-windows-access/# Доступ к Studio из Windows 11 и настройка hosts
│   │   └── server-hardening/     # Усиление безопасности сервера и мониторинг
│   ├── agents/                   # Специализированные субагенты
│   │   ├── supabase-architect.md # Архитектор сервисов и слоев Compose
│   │   ├── deployment-verifier.md# Исполнитель тестов и валидации эндпоинтов
│   │   └── security-auditor.md   # Аудитор безопасности, маскирования и портов
│   ├── hooks.json                # Хуки жизненного цикла PreToolUse и PostToolUse
│   ├── mcp_config.json           # Конфигурация серверов Model Context Protocol
│   ├── scripts/                  # Скрипты автоматической проверки и аудита
│   │   ├── audit-secrets.sh
│   │   ├── pre-tool-audit.sh
│   │   └── post-tool-audit.sh
│   └── plugins/                  # Плагины рабочей области
│       └── supabase-stack-ops/
│           └── plugin.json
├── cache/                        # Локальное хранилище кэша (не отслеживается в git)
│   ├── certs/                    # Архивы сертификатов Let's Encrypt (stage, prod)
│   └── images/                   # Экспортированные архивы образов (*.tar) и манифест
├── config/
│   ├── supabase-stack.conf.example # Эталонный безопасный шаблон конфигурации
│   ├── supabase-stack.conf       # Активная конфигурация (в .gitignore)
│   └── dev-root-ca.crt           # Экспортированный корневой сертификат Dev для Windows 11
├── docs/                         # Техническая документация и спецификации
│   ├── README.md                 # Каталог и оглавление документации
│   ├── architecture.md           # Архитектура системы, топология и безопасность
│   ├── production-guide.md       # Руководство по поддержанию уровня Production
│   ├── plan.md                   # План реализации и декомпозиция этапов
│   └── walkthrough.md            # Отчет о тестировании и верификации
├── overlays/
│   └── docker-compose.custom.yml # Слой Compose для шаблонов писем и сертификатов Nginx
├── scripts/                      # Скрипты клиентской автоматизации и PowerShell
│   ├── Manage-HostsFile.ps1      # Управление файлом hosts Windows 11 с бэкапами
│   └── Modules/HostsManager/     # Модуль PowerShell (PSM1 / PSD1)
├── services/                     # Фоновые службы и демоны
│   ├── supabase-exporter.sh      # Экспортер метрик Prometheus для контейнеров Supabase
│   ├── supabase-watchdog.py      # Демон сторожевого контроля ресурсов и контейнеров
│   ├── supabase-tg-bot.py        # Мульти-хостовый интерактивный Telegram-бот
│   └── tg_bot/                   # Модульный пакет Telegram-бота
├── templates/
│   └── email/                    # Адаптивные HTML-шаблоны транзакционных писем
│       ├── confirmation.html
│       ├── recovery.html
│       ├── magic_link.html
│       ├── invite.html
│       └── email_change.html
├── tests/
│   ├── test_cli.sh               # Тесты интерфейса CLI и флагов
│   ├── test_mask.sh              # Тесты фильтра маскирования секретов
│   ├── test_config.sh            # Тесты загрузчика конфигурации и профилей
│   ├── test_ssl.sh               # Тесты генерации сертификатов OpenSSL SAN
│   ├── test_ssh.sh               # Тесты подключения по SSH и через Jump-хост
│   ├── test_cache.sh             # Тесты кэширования сертификатов и образов
│   ├── test_harden.sh            # Модульные тесты усиления безопасности
│   └── run_all.sh                # Запуск всех тестов проекта
├── supabase-master/              # Официальный репозиторий Supabase (read-only)
│   └── docker/                   # Оригинальные compose-файлы и скрипты
├── supabase-stack.sh             # Симлинк на bin/supabase-stack
├── .gitignore                    # Исключения версионного контроля для защиты секретов
├── .gitattributes                # Принудительные LF окончания строк
├── README.md                     # Каноническая документация на английском языке
└── README_RU.md                  # Полная русскоязычная документация
```

---

## 4. Поддерживаемые операционные системы

Любые современные дистрибутивы Linux с поддержкой systemd и Docker Engine:
- **Debian / Ubuntu и производные**: Debian 11+, выпуски Ubuntu LTS и др.
- **RHEL / Fedora и производные**: RHEL 8+, CentOS Stream, Rocky Linux, AlmaLinux, Fedora и др.
- **Другие дистрибутивы**: любые системы, совместимые с Docker Engine и systemd.

### Зависимости локальной машины
- `bash` (v4.4+)
- `ssh`, `scp` (клиент OpenSSH)
- `curl`, `jq`
- `openssl` (v1.1+)

---

## 5. Единая конфигурация

1. Создайте рабочий конфигурационный файл из шаблона:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   ```
2. Заполните параметры хостов, учетных данных и почты в `config/supabase-stack.conf`:

```ini
# Глобальные параметры стека
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"
STACK_ENABLE_CUSTOM_EMAIL="true"

# Профиль безопасности и усиления хоста
SERVER_PROFILE="standalone"
SSH_PUBLIC_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5... user@workstation"

# Система круглосуточного мониторинга и Telegram-сторож
MONITORING_ENGINE="victoriametrics"
VICTORIAMETRICS_RETENTION="1m"
VICTORIA_METRICS_URL="http://127.0.0.1:8428"
TELEGRAM_BOT_TOKEN="123456789:ABCdefGHIjklMNOpqrsTUVwxyz"
TELEGRAM_OWNER_ID="123456789"
ALERT_CPU_THRESHOLD="90.0"
ALERT_RAM_THRESHOLD="90.0"
ALERT_DISK_THRESHOLD="85.0"
TELEGRAM_BOT_RUNNER="dev"

# Глобальные параметры SMTP-релея
SMTP_HOST="<SMTP_HOST>"
SMTP_PORT="587"
SMTP_USER="<SMTP_USER>"
SMTP_PASS="your_smtp_password"
SMTP_ADMIN_EMAIL="<SMTP_ADMIN_EMAIL>"
SMTP_SENDER_NAME="Supabase Stack"

# ------------------------------------------------------------------------------
# Централизованный шаблон Jump-хоста / SSH Bastion (Опционально)
# ------------------------------------------------------------------------------
# Единый централизованный шаблон, общий для всех окружений (dev, stage, prod).
# Активируется флагом CLI '--jump' (или '--use-jump'), либо установкой USE_JUMP_HOST="true".
# При отключенном режиме (или с флагом '--no-jump') соединение выполняется напрямую.
USE_JUMP_HOST="false"
JUMP_HOST="<JUMP_HOST_IP>"
JUMP_PORT="22"
JUMP_USER="bastion"
JUMP_AUTH_METHOD="key"              # "key" | "password" | "both"
JUMP_SSH_KEY="~/.ssh/id_ed25519"
JUMP_PASS=""

# ------------------------------------------------------------------------------
# Профили целевых окружений (dev, stage, prod)
# ------------------------------------------------------------------------------
# Dev (локальная машина / VMware)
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

# Stage (облачный VPS)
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

# Prod (Production облачный VPS)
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

Когда целевые серверы находятся в закрытых подсетях, за корпоративным межсетевым экраном или в средах, где прямой исходящий публичный TCP-трафик заблокирован, подключение и управление серверами можно проксировать через централизованный Jump-хост (SSH Bastion).

### Единый шаблон в конфигурации
Вместо дублирования параметров бастиона (IP, порт, учетные записи) в секции каждой отдельной машины (`dev`, `stage`, `prod`), данные вынесены в отдельный раздел Раздела 6 файла `config/supabase-stack.conf`:
- `USE_JUMP_HOST`: Поведение по умолчанию (`true` — использовать бастион, `false` — прямое подключение).
- `JUMP_HOST`: IP-адрес или доменное имя Jump-хоста.
- `JUMP_PORT`: Порт SSH бастиона (по умолчанию `22`).
- `JUMP_USER`: Имя пользователя на бастионе.
- `JUMP_AUTH_METHOD`: Способ аутентификации (`key`, `password` или `both`).
- `JUMP_SSH_KEY`: Путь к приватному SSH-ключу.
- `JUMP_PASS`: Пароль для бастиона (обрабатывается без интерактивных запросов через `SSH_ASKPASS`).

### Динамическая активация через флаги CLI
Использование Jump-хоста можно гибко включать или отключать для любой команды и любого окружения (`dev`, `stage`, `prod`):

```bash
# Принудительно включить маршрутизацию через Jump-хост
./bin/supabase-stack -e stage --jump check-connection
./bin/supabase-stack -e prod --jump setup
./bin/supabase-stack -e stage -j verify

# Принудительно обойти Jump-хост и подключиться напрямую к серверу
./bin/supabase-stack -e stage --no-jump check-connection
./bin/supabase-stack -e prod --direct setup
```

---

## 7. Автоматическое безопасное обновление SSH known_hosts

### Суть проблемы
При переустановке операционной системы или пересоздании виртуального сервера демон OpenSSH генерирует новую пару ключей хоста (`/etc/ssh/ssh_host_*_key`).

Даже если IP-адрес или доменное имя сервера остались прежними, в файле `~/.ssh/known_hosts` рабочей станции сохраняется старый отпечаток ключа. В результате любая последующая команда SSH или SCP немедленно прерывается критической ошибкой безопасности:
```text
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
IT IS POSSIBLE THAT SOMEONE IS DOING SOMETHING NASTY!
Host key verification failed.
```

### Почему ручное удаление всего файла опасное решение
Часто проблему решают полным удалением файла `rm ~/.ssh/known_hosts`. **Это грубая ошибка и нарушение безопасности**:
- Безвозвратно стираются проверенные отпечатки других серверов инфраструктуры.
- Удаляются доверенные ключи хостингов репозиториев (GitHub, GitLab, Bitbucket), что делает будущие соединения уязвимыми для атак Man-in-the-Middle.

### Безопасное автоматическое решение (`lib/known_hosts.sh`)
Supabase Stack автоматически и безопасно устраняет рассинхронизацию ключей:
1. **Точечное удаление записей**: Используются команды `ssh-keygen -R <host>` и `ssh-keygen -R [<host>]:<port>`, удаляющие *только* записи, относящиеся к переустановленному серверу и его порту. Все остальные хосты остаются в неприкосновенности.
2. **Резервная копия с миллисекундами**: Перед любым изменением создаётся автоматическая резервная копия `known_hosts` (например, `known_hosts.bak.YYYYMMDD_HHMMSS_mmm`).
3. **Политика Accept-New**: Соединения используют опцию `-o StrictHostKeyChecking=accept-new`, позволяющую автоматически принимать новые легитимные ключи без зависания на интерактивном вопросе `yes/no`.
4. **Автоматический перехват ошибок соединения**: При возникновении ошибки несоответствия ключа скрипт на лету распознаёт конфликт, удаляет устаревший отпечаток, запрашивает новый публичный ключ через `ssh-keyscan` и прозрачно перезапускает команду без необходимости ручного вмешательства.
5. **Поддержка Jump-хоста**: Автоматическое исправление применяется как к целевым машинам, так и к бастиону Jump-хоста.

### Команды CLI для ручного управления ключами
```bash
# Точечно удалить устаревший ключ целевого сервера из known_hosts
./bin/supabase-stack -e dev clean-known-hosts
./bin/supabase-stack -e stage clean-known-hosts
./bin/supabase-stack -e prod clean-known-hosts

# Обновить ключ (точечное удаление + сканирование нового ключа через keyscan)
./bin/supabase-stack -e dev refresh-known-hosts
./bin/supabase-stack -e stage refresh-known-hosts
./bin/supabase-stack -e prod refresh-known-hosts

# Развертывание с предварительной очисткой ключа в known_hosts
./bin/supabase-stack -e stage setup --clean-known-hosts
```

---

## 8. Справочник команд CLI и флагов оригинальных скриптов

### Глобальные флаги CLI
Все команды поддерживают следующие параметры:

| Флаг | Короткий | Описание |
|:---|:---|:---|
| `--env <dev\|stage\|prod>` | `-e` | Выбор целевого окружения (по умолчанию: `dev`) |
| `--config <file>` | `-c` | Путь к файлу конфигурации (по умолчанию: `config/supabase-stack.conf`) |
| `--jump` / `--use-jump` | `-j` | Принудительно маршрутизировать трафик через Jump-хост |
| `--no-jump` / `--direct` | | Отключить Jump-хост и подключиться напрямую |
| `--clean-known-hosts` | | Удалить устаревший ключ сервера из `known_hosts` перед запуском |
| `--studio-credentials` | `-s` | Вывести URL и реквизиты доступа к Supabase Studio |
| `--help` | `-h` | Справка по использованию и список команд |
| `--version` | `-v` | Версия оркестратора |

### Развёртывание и жизненный цикл
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `setup` | Подготовка хоста, синхронизация файлов, генерация ключей и запуск | `--skip-deps`, `--with-aws`, `-p\|--project-dir <dir>`, `-y\|--yes`, `--jump`, `--no-jump`, `--clean-known-hosts`, `--force-renewal`, `--update-images`, `--skip-image-cache` |
| `start` / `up` | Запуск всех сервисов (`docker compose up -d --wait`) | Нет |
| `stop` / `down` | Остановка всех сервисов (`docker compose down`) | Нет |
| `restart` | Перезапуск стека или отдельных контейнеров | `[сервисы...]`, `--except <сервис>...` |
| `recreate` | Принудительное пересоздание сервисов | `[сервисы...]`, `--except <сервис>...` |
| `status` / `ps` | Список запущенных контейнеров и состояние здоровья | Нет |
| `logs` | Просмотр логов в реальном времени | `[сервис]` |
| `pull` | Загрузка образов всех контейнеров | Нет |
| `update` | Обновление стека через скрипт вендора `update.sh` | `--dry-run`, `--to <tag>`, `--from <ref>`, `-y\|--yes` |
| `reset` | Полная очистка данных и сброс через `reset.sh` | `-y` |

### Безопасность, мониторинг и known_hosts
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `harden` | Миграция SSH на порт 22222, 3-портовый файрвол, изоляция `DOCKER-USER` | Нет |
| `setup-monitoring` | Развертывание VictoriaMetrics и экспортера метрик контейнеров | Нет |
| `setup-tg-bot` | Развертывание автономного Telegram-бота для мониторинга | Нет |
| `clean-known-hosts` | Точечное удаление ключа хоста из клиентского `known_hosts` | Нет |
| `refresh-known-hosts` | Точечное удаление и обновление ключа через `ssh-keyscan` | Нет |
| `check-urls` | Проверка доступности внешних зеркал и ссылок скачивания | Нет |

### Криптографические ключи и утилиты вендора
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `generate-keys` | Генерация секретов и симметричных ключей | `--update-env`, `--unmask` |
| `add-new-auth-keys` | Генерация асимметричной пары EC P-256 и новых ключей API | `--update-env`, `--unmask` |
| `rotate-new-api-keys` | Ротация непрозрачных ключей API (`sb_publishable_`, `sb_secret_`) | `--update-env`, `--unmask` |
| `upgrade-pg17` | Обновление PostgreSQL с версии 15 до 17 без потери данных | `--yes` |
| `db-passwd` | Смена паролей баз данных PostgreSQL | Интерактивно / через `.env` |
| `reassign-owner` | Переназначение прав на схему `public` роли `postgres` | Нет |

### Доступ к Studio и вспомогательные команды
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `-s, --studio-credentials` | Вывод параметров доступа к Studio (URL, логин, пароль) | Глобальный флаг |
| `studio-credentials` | Вывод учетных данных Studio в терминал | Подкоманда |
| `hosts` | Вывод сопоставления доменов для `/etc/hosts` и Windows 11 | `--windows` / `-w`, `--apply` |
| `export-dev-ca` | Экспорт корневого сертификата Dev Root CA для Windows 11 | `[целевой_файл]` |
| `verify` | Сквозное автоматизированное тестирование всех сервисов | Нет |
| `check-connection` | Проверка доступности SSH и прав sudo | Нет |

### Локальное кэширование и ускорение
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `backup-certs` | Сохранение сертификатов Let's Encrypt в локальный кэш | `[окружение]` |
| `restore-certs` | Восстановление сертификатов из локального кэша на сервер | `[окружение]` |
| `cert-status` | Просмотр состояния и срока действия кэшированных сертификатов | `[окружение]` |
| `cache-images` | Выгрузка образов контейнеров стека в локальный кэш | `[--force]` |
| `load-images` | Загрузка кэшированных образов контейнеров на сервер | Нет |
| `update-images` | Скачивание свежих образов из реестров и обновление кэша | Нет |
| `image-status` | Просмотр состава и размера локального кэша образов | Нет |
| `recreate` | Принудительное пересоздание контейнеров | `[сервисы...]`, `--except <сервис>...` |
| `status` / `ps` | Статус работы контейнеров и открытые порты | Нет |
| `logs` | Просмотр логов в реальном времени | `[сервис]` |
| `pull` | Скачивание актуальных образов контейнеров | Нет |
| `update` | Обновление на месте через оригинальный `update.sh` | `--dry-run`, `--to <tag>`, `--from <ref>`, `-y\|--yes` |
| `reset` | Полная очистка данных и сброс через оригинальный `reset.sh` | `-y` |

### Криптографические ключи и утилиты вендора
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `generate-keys` | Генерация базовых секретов и симметричных JWT-ключей | `--update-env`, `--unmask` |
| `add-new-auth-keys` | Генерация асимметричной пары EC P-256 и непрозрачных API-ключей | `--update-env`, `--unmask` |
| `rotate-new-api-keys` | Ротация непрозрачных API-ключей (`sb_publishable_`, `sb_secret_`) | `--update-env`, `--unmask` |
| `upgrade-pg17` | Обновление PostgreSQL с версии 15 до 17 без потери данных | `--yes` |
| `db-passwd` | Интерактивная смена паролей пользователей базы данных | Интерактивно / `.env` |
| `reassign-owner` | Переназначение объектов схемы `public` пользователю `postgres` | Нет |

### Studio и помощники доступа
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `-s, --studio-credentials` | Отображение URL, логина и пароля Studio | Глобальный флаг |
| `studio-credentials` | Отображение учетных данных Studio и инструкций | Подкоманда |
| `hosts` | Показ настроек сопоставления доменов | `--windows` / `-w`, `--apply` |
| `export-dev-ca` | Экспорт Dev Root CA для хранилища доверенных сертификатов Windows 11 | `[файл_назначения]` |
| `verify` | Сквозное автоматизированное тестирование всех сервисов по HTTPS | Нет |
| `check-connection` | Проверка сетевой связности по SSH до целевого сервера | Нет |

### Локальное кэширование и оптимизация
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `backup-certs` | Резервное копирование сертификатов SSL с удаленного сервера в локальный кэш | `[env]` |
| `restore-certs` | Восстановление кэшированных сертификатов в volume целевого сервера | `[env]` |
| `cert-status` | Отображение статуса и срока действия кэшированных сертификатов | `[env]` |
| `cache-images` | Сохранение образов контейнеров стека в локальный кэш | `[--force]` |
| `load-images` | Потоковая загрузка кэшированных образов на целевой сервер | Нет |
| `update-images` | Загрузка свежих образов из реестров и обновление локального кэша | Нет |
| `image-status` | Вывод состояния кэша контейнерных образов и манифеста | Нет |

---

## 7. Маскирование секретов в терминале

При развертывании стека (`setup`) и генерации ключей (`generate-keys`, `add-new-auth-keys`, `rotate-new-api-keys`) весь консольный вывод фильтруется в реальном времени. Все секретные данные защищаются надежными масками:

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

Реальные значения секретов безопасно записываются в файл `.env` на целевом сервере оригинальными процедурами вендора. Для вывода открытых ключей при необходимости используйте флаг `--unmask`:
```bash
./supabase-stack.sh -e dev generate-keys --unmask
```

---

## 8. Доступ к Supabase Studio из браузера Windows 11

### Шаг 1: Настройка hosts в Windows 11
Для удобного управления сопоставлением доменов в файле `C:\Windows\System32\drivers\etc\hosts` разработан специальный PowerShell-скрипт `scripts/Manage-HostsFile.ps1`, который автоматически создаёт резервную копию перед любыми изменениями и сбрасывает кэш DNS-клиента Windows.

Запустите **PowerShell от имени Администратора**:

**Добавление / обновление сопоставления доменов (с автоматическим бэкапом):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress <DEV_HOST_IP> -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
```

**Отмена / удаление сопоставления доменов (с автоматическим бэкапом):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames <DEV_DOMAIN>, <DEV_LOCALHOST>
```

**Восстановление файла hosts из последней резервной копии:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Быстрый однострочный вариант (без сохранения бэкапа):*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n<DEV_HOST_IP> <DEV_DOMAIN> <DEV_LOCALHOST>"
```

Проверьте сетевую связность по HTTPS:
```powershell
Test-NetConnection -ComputerName <DEV_DOMAIN> -Port 443
```

### Шаг 2: Установка Dev Root CA (устраняет предупреждения браузера)
Экспортируйте корневой сертификат локального CA с dev машины:
```bash
./supabase-stack.sh -e dev export-dev-ca
```

Установите сертификат в доверенные корневые центры сертификации Windows 11 (PowerShell от Администратора):
```powershell
Import-Certificate -FilePath ".\config\dev-root-ca.crt" -CertStoreLocation Cert:\LocalMachine\Root
```

### Шаг 3: Открытие Studio в браузере
Перейдите по адресу:
```text
https://<DEV_DOMAIN>/
```
*(Также доступно прямое открытие по IP-адресу: `https://<DEV_HOST_IP>/`)*

При появлении окна HTTP Basic Auth введите логин и пароль, полученные в следующем разделе.

---

## 9. Получение логина и пароля Studio

Для получения актуальных данных для входа используйте глобальный флаг:
```bash
./supabase-stack.sh -e dev --studio-credentials
```
Или подкоманду:
```bash
./supabase-stack.sh -e dev studio-credentials
```

Пример вывода:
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

Для окружения Stage VPS:
```bash
./bin/supabase-stack -e stage --studio-credentials
```

Для окружения Prod VPS:
```bash
./bin/supabase-stack -e prod --studio-credentials
```

---

## 12. Пошаговое руководство по ручной подготовке и развёртыванию серверов

Данный раздел содержит исчерпывающие, пошаговые и воспроизводимые инструкции для ручной подготовки операционной системы, настройки контура сетевой безопасности, генерации сертификатов SSL/TLS, заполнения переменных окружения и запуска Supabase Stack на **любом** целевом сервере (`dev`, `stage`, `prod`) без использования автоматических скриптов-оркестраторов.

Все три окружения обладают равным приоритетом и следуют единым архитектурным стандартам.

---

### Фаза 1: Подготовка ОС и установка Docker

Применимо к серверам **Dev**, **Stage** и **Prod**.

#### 1. Обновление пакетов и установка базовых утилит
**Для систем Debian / Ubuntu:**
```bash
sudo apt-get update -y && sudo apt-get upgrade -y
sudo apt-get install -y curl wget git openssl jq tar iptables ufw coreutils
```

**Для систем RHEL / CentOS / Rocky Linux / Fedora:**
```bash
sudo dnf update -y
sudo dnf install -y curl wget git openssl jq tar iptables ufw coreutils
```

#### 2. Установка Docker Engine и плагина Docker Compose
```bash
# Удаление устаревших версий пакетов
sudo apt-get remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true

# Установка официального репозитория и пакетов Docker
curl -fsSL https://get.docker.com | sudo sh

# Включение и запуск демона Docker
sudo systemctl enable --now docker

# Добавление текущего пользователя в группу docker (устраняет необходимость sudo для docker)
sudo usermod -aG docker "$USER"
newgrp docker
```

---

### Фаза 2: Усиление безопасности и 3-портовый файрвол (изоляция DOCKER-USER)

Единая политика изоляции периметра для **Dev**, **Stage** и **Prod**:

#### 1. Создание выделенного пользователя для автоматизации
```bash
# Dev: developer | Stage: stage-user | Prod: deployer
TARGET_USER="deployer"

sudo useradd -m -s /bin/bash "$TARGET_USER"
sudo usermod -aG docker,sudo "$TARGET_USER" 2>/dev/null || sudo usermod -aG docker,wheel "$TARGET_USER"

# Добавление публичного SSH-ключа рабочей станции
sudo mkdir -p "/home/$TARGET_USER/.ssh"
echo "ssh-ed25519 AAAAC3NzaC... your_workstation_key" | sudo tee -a "/home/$TARGET_USER/.ssh/authorized_keys"
sudo chmod 700 "/home/$TARGET_USER/.ssh"
sudo chmod 600 "/home/$TARGET_USER/.ssh/authorized_keys"
sudo chown -R "$TARGET_USER:$TARGET_USER" "/home/$TARGET_USER/.ssh"
```

#### 2. Миграция демона SSH на защищённый порт 22222
```bash
# Создание конфигурационного drop-in файла для OpenSSH
sudo mkdir -p /etc/ssh/sshd_config.d
sudo tee /etc/ssh/sshd_config.d/99-hardened.conf << 'EOF'
Port 22222
PermitRootLogin prohibit-password
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 5
ClientAliveInterval 300
ClientAliveCountMax 2
EOF

# Проверка синтаксиса и перезапуск службы SSH
sudo sshd -t && sudo systemctl restart ssh || sudo systemctl restart sshd
```

#### 3. Настройка автономного 3-портового файрвола
Публично разрешены только три сетевых порта: SSH (`22222`), HTTP (`80`) и HTTPS (`443`). Любой другой входящий трафик блокируется.

```bash
# Разрешение только необходимых портов
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 22222/tcp comment 'Hardened SSH'
sudo ufw allow 80/tcp comment 'HTTP (ACME challenge & HTTPS redirect)'
sudo ufw allow 443/tcp comment 'HTTPS (Nginx Edge Proxy)'

# Активация файрвола
sudo ufw --force enable
```

#### 4. Критическая изоляция цепочки `DOCKER-USER`
> [!IMPORTANT]
> По умолчанию Docker управляет правилами `iptables` напрямую, пробрасывая порты контейнеров (например, PostgreSQL `5432`, Kong `8000`, Studio `3000`) в обход UFW и правил ОС наружу в интернет. Цепочка `DOCKER-USER` обязательна для предотвращения утечки внутренних сервисов:

```bash
# Изоляция внутренних портов контейнеров Docker от внешних интерфейсов
sudo iptables -I DOCKER-USER -i lo -j ACCEPT
sudo iptables -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
# Блокировка прямого внешнего доступа к внутренним контейнерам
sudo iptables -A DOCKER-USER -j RETURN
```

---

### Фаза 3: Структура каталогов и неизменяемые исходники

```bash
# Создание базового каталога проекта
sudo mkdir -p /opt/supabase-project
sudo chown -R "$USER:$USER" /opt/supabase-project
cd /opt/supabase-project

# Размещение файлов проекта
# ВНИМАНИЕ: Оригинальные файлы вендора в supabase-master/docker/* строго неизменяемы!
mkdir -p overlays volumes/db/data volumes/storage volumes/nginx/ssl cache/certs cache/images
```

---

### Фаза 4: Настройка сертификатов SSL/TLS (Dev, Stage, Prod)

#### Вариант A: Dev-окружение (Локальная машина / VMware) - Самоподписанный OpenSSL SAN
```bash
TARGET_IP="<DEV_HOST_IP>"
TARGET_DOMAIN="<DEV_DOMAIN>"

# 1. Генерация корневого центра сертификации Dev Root CA
openssl genrsa -out dev-root-ca.key 4096
openssl req -x509 -new -nodes -key dev-root-ca.key -sha256 -days 3650 \
  -subj "/C=RU/ST=DevState/L=DevCity/O=SupabaseDev/CN=Supabase Dev Root CA" \
  -out dev-root-ca.crt

# 2. Создание приватного ключа и CSR с Subject Alternative Names (SAN)
openssl genrsa -out server.key 2048
cat > san.cnf << EOF
[req]
distinguished_name = req_distinguished_name
req_extensions = v3_req
prompt = no
[req_distinguished_name]
CN = ${TARGET_DOMAIN}
[v3_req]
keyUsage = keyEncipherment, dataEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names
[alt_names]
DNS.1 = ${TARGET_DOMAIN}
DNS.2 = dev.localhost
DNS.3 = localhost
IP.1 = ${TARGET_IP}
IP.2 = 127.0.0.1
EOF

openssl req -new -key server.key -out server.csr -config san.cnf
openssl x509 -req -in server.csr -CA dev-root-ca.crt -CAkey dev-root-ca.key \
  -CAcreateserial -out server.crt -days 825 -sha256 -extfile san.cnf -extensions v3_req

# Перенос сертификатов в том Nginx
mv server.crt volumes/nginx/ssl/
mv server.key volumes/nginx/ssl/
```

#### Вариант B: Окружения Stage и Prod - Автоматический Let's Encrypt
```bash
TARGET_DOMAIN="<STAGE_DOMAIN_OR_PROD_DOMAIN>"
ADMIN_EMAIL="admin@<STAGE_DOMAIN_OR_PROD_DOMAIN>"

# 1. Генерация параметров Диффи-Хеллмана (усиление Forward Secrecy)
openssl dhparam -out volumes/nginx/ssl/dhparam.pem 2048

# 2. Сертификаты Let's Encrypt автоматически запрашиваются контейнером
# Nginx-Certbot по протоколу ACME HTTP-01 на 80 порту при первом запуске стека.
```

---

### Фаза 5: Переменные окружения и генерация секретов (`.env`)

Генерация криптографически стойких секретов и заполнение `/opt/supabase-project/docker/.env`:

```bash
cd /opt/supabase-project/docker
cp .env.example .env

# Генерация безопасных случайных строк
POSTGRES_PASS=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 32)
JWT_SECRET=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 40)
DASHBOARD_PASS=$(openssl rand -base64 24 | tr -dc 'a-zA-Z0-9' | head -c 24)
VAULT_KEY=$(openssl rand -hex 16)
PG_META_KEY=$(openssl rand -hex 16)
SECRET_BASE=$(openssl rand -base64 32 | tr -dc 'a-zA-Z0-9' | head -c 64)

# Запись сгенерированных секретов в .env
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${POSTGRES_PASS}|" .env
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=${JWT_SECRET}|" .env
sed -i "s|^DASHBOARD_PASSWORD=.*|DASHBOARD_PASSWORD=${DASHBOARD_PASS}|" .env
sed -i "s|^VAULT_ENC_KEY=.*|VAULT_ENC_KEY=${VAULT_KEY}|" .env
sed -i "s|^PG_META_CRYPTO_KEY=.*|PG_META_CRYPTO_KEY=${PG_META_KEY}|" .env
sed -i "s|^SECRET_KEY_BASE=.*|SECRET_KEY_BASE=${SECRET_BASE}|" .env

# Настройка Studio и Meta под непривилегированным пользователем postgres
sed -i "s|^POSTGRES_USER_READ_WRITE=.*|POSTGRES_USER_READ_WRITE=postgres|" .env
sed -i "s|^PG_META_DB_USER=.*|PG_META_DB_USER=postgres|" .env

# Настройка внешнего домена и URL
DOMAIN="<TARGET_DOMAIN>"
sed -i "s|^API_EXTERNAL_URL=.*|API_EXTERNAL_URL=https://${DOMAIN}:443|" .env
sed -i "s|^SUPABASE_PUBLIC_URL=.*|SUPABASE_PUBLIC_URL=https://${DOMAIN}|" .env
sed -i "s|^SITE_URL=.*|SITE_URL=https://${DOMAIN}|" .env

# Настройка параметров SMTP-релея
sed -i "s|^SMTP_ADMIN_EMAIL=.*|SMTP_ADMIN_EMAIL=admin@${DOMAIN}|" .env
sed -i "s|^SMTP_HOST=.*|SMTP_HOST=<SMTP_HOST>|" .env
sed -i "s|^SMTP_PORT=.*|SMTP_PORT=587|" .env
sed -i "s|^SMTP_USER=.*|SMTP_USER=<SMTP_USER>|" .env
sed -i "s|^SMTP_PASS=.*|SMTP_PASS=<SMTP_PASS>|" .env
```

---

### Фаза 6: Запуск стека Docker Compose

Запуск всех сервисов Supabase с подключением оверлеев:

```bash
cd /opt/supabase-project/docker

# Запуск стека с подключением слоя оверлеев
docker compose \
  -f docker-compose.yml \
  -f ../overlays/docker-compose.custom.yml \
  up -d --wait

# Проверка состояния контейнеров
docker compose ps
```

---

### Фаза 7: Перенос прав на схему базы данных

Реализация **модели без суперпользователя** (Non-Superuser Model) в PostgreSQL:

```bash
# Выполнение SQL-скрипта миграции прав внутри контейнера базы данных
docker compose exec -T db psql -U supabase_admin -d postgres << 'EOF'
-- Переназначение схемы public роли postgres
ALTER SCHEMA public OWNER TO postgres;

-- Переназначение всех существующих таблиц схемы public
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN (SELECT tablename FROM pg_tables WHERE schemaname = 'public') LOOP
        EXECUTE 'ALTER TABLE public.' || quote_ident(r.tablename) || ' OWNER TO postgres';
    END LOOP;
END $$;

-- Переназначение представлений, процедур и последовательностей
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN (SELECT sequence_name FROM information_schema.sequences WHERE sequence_schema = 'public') LOOP
        EXECUTE 'ALTER SEQUENCE public.' || quote_ident(r.sequence_name) || ' OWNER TO postgres';
    END LOOP;
END $$;
EOF

# Проверка: число объектов схемы public во владении supabase_admin должно быть равно 0
docker compose exec -T db psql -U supabase_admin -d postgres -t -c \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_owner = 'supabase_admin';"
# Ожидаемый результат: 0
```

---

### Фаза 8: Развертывание мониторинга и Telegram-сторожа

```bash
# Запуск контейнера хранилища метрик VictoriaMetrics
docker run -d \
  --name victoriametrics \
  --restart unless-stopped \
  -p 127.0.0.1:8428:8428 \
  -v /opt/supabase-project/volumes/victoriametrics:/victoria-metrics-data \
  victoriametrics/victoria-metrics:v1.96.0 \
  -retentionPeriod=1m

# Настройка системной службы сторожевого демона
sudo cp services/supabase-watchdog.py /opt/supabase-project/services/
sudo tee /etc/systemd/system/supabase-watchdog.service << 'EOF'
[Unit]
Description=Supabase Stack Resource & Container Watchdog
After=docker.service

[Service]
Type=simple
ExecStart=/usr/bin/python3 /opt/supabase-project/services/supabase-watchdog.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now supabase-watchdog
```

---

## 13. Автоматизированное развёртывание через CLI (Dev, Stage, Prod)

Утилита-оркестратор `bin/supabase-stack` полностью автоматизирует все указанные выше фазы одной командой для каждого из трёх окружений.

### 1. Предварительная проверка ссылок
Проверка доступности зеркал и ссылок загрузки перед началом работы:
```bash
./bin/supabase-stack check-urls
```

### 2. Окружение разработки (`dev`)
```bash
# Проверка сетевой доступности и прав
./bin/supabase-stack -e dev check-connection

# Развёртывание стека (подготовка, генерация ключей, оверлеи, запуск)
./bin/supabase-stack -e dev setup

# Сквозное автоматическое тестирование здоровья сервисов
./bin/supabase-stack -e dev verify

# Получение реквизитов доступа к Studio
./bin/supabase-stack -e dev --studio-credentials

# Экспорт корневого сертификата Dev Root CA для Windows 11
./bin/supabase-stack -e dev export-dev-ca
```

### 3. Окружение предпромышленного тестирования (`stage`)
```bash
# Проверка доступности (с опциональным Jump-хостом)
./bin/supabase-stack -e stage check-connection --jump

# Усиление безопасности сервера (миграция SSH на порт 22222, 3-портовый файрвол)
./bin/supabase-stack -e stage harden --jump

# Развёртывание стека (маршрутизация через Jump-хост и сертификат Let's Encrypt)
./bin/supabase-stack -e stage setup --jump

# Сквозное тестирование работоспособности
./bin/supabase-stack -e stage verify --jump

# Получение реквизитов доступа к Studio
./bin/supabase-stack -e stage --studio-credentials
```

### 4. Промышленное Production-окружение (`prod`)
```bash
# Проверка доступности (с опциональным Jump-хостом)
./bin/supabase-stack -e prod check-connection --jump

# Усиление безопасности (порт 22222, 3-портовый файрвол, изоляция DOCKER-USER)
./bin/supabase-stack -e prod harden --jump

# Развёртывание промышленного стека (Let's Encrypt, модель без суперпользователя, SMTP)
./bin/supabase-stack -e prod setup --jump

# Сквозное тестирование работоспособности
./bin/supabase-stack -e prod verify --jump

# Получение реквизитов доступа к Studio
./bin/supabase-stack -e prod --studio-credentials

# Сохранение сертификатов Let's Encrypt в локальный кэш
./bin/supabase-stack -e prod backup-certs
```

---

## 14. Безопасность: удаление прав суперпользователя

В строгом соответствии с рекомендациями безопасности Supabase:
1. Supabase Studio и Postgres-Meta подключаются под стандартным пользователем `postgres` вместо `supabase_admin`:
   - `POSTGRES_USER_READ_WRITE=postgres`
   - `PG_META_DB_USER=postgres`
2. Все объекты схемы `public` (таблицы, представления, функции, типы) переназначаются от `supabase_admin` к `postgres`.
3. Модуль верификации автоматически подтверждает, что `supabase_admin` владеет ровно `0` объектов в схеме `public`.

---

## 15. Кастомные шаблоны email

Адаптивные HTML-шаблоны раздаются внутренним HTTP-сервером Nginx (`http://nginx:8088/email-templates/`) и подключены к GoTrue:
- `confirmation.html` - подтверждение регистрации
- `recovery.html` - сброс пароля
- `magic_link.html` - вход по волшебной ссылке
- `invite.html` - приглашение пользователя
- `email_change.html` - подтверждение смены адреса

---

## 16. Протокол S3 (S3 Gateway)

Хранилище Supabase Storage предоставляет шлюз AWS S3 по адресу `/storage/v1/s3` с поддержкой подписи SigV4.

Пример работы через AWS CLI:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://<DEV_DOMAIN>/storage/v1/s3 s3 ls
```

---

## 17. Аналитика и сбор логов (Logflare + Vector)

Стек включает готовый контур наблюдаемости:
- `analytics`: Logflare сервер для сбора событий
- `vector`: сборщик системных логов Docker и передача в Logflare
- Logs Explorer в Supabase Studio: отображение логов базы данных, аутентификации и API

---

## 18. Локальное кэширование и ускорение тестирования

Для защиты от внешних лимитов и ускорения повторных циклов тестирования в `supabase-stack` реализованы независимые механизмы локального кэширования сертификатов и контейнерных образов. Все файлы кэша строго исключены из git (`.gitignore`).

### Кэширование SSL-сертификатов (Stage и Prod)
Let's Encrypt имеет жёсткий лимит: не более 5 одинаковых сертификатов в неделю для одного домена. При частом переразвёртывании чистых стендов этот лимит может заблокировать получение сертификатов на 7 дней.

Скрипт автоматически сохраняет сертификаты, аккаунт ACME, метаданные продления и параметры DH из тома `supabase_nginx_letsencrypt` в локальный каталог `cache/certs/<env>/`:

- **Автоматическое восстановление**: При запуске `setup` для `stage` или `prod`, если в локальном кэше есть действующий сертификат, он автоматически восстанавливается в том Nginx до запуска контейнеров. Запросы к ACME Let's Encrypt не выполняются, лимиты не тратятся.
- **Автоматическое сохранение**: После первого успешного развёртывания свежевыпущенный сертификат автоматически синхронизируется в локальный кэш.
- **Команды управления**:
  ```bash
  # Проверить статус кэша сертификатов и срок действия
  ./bin/supabase-stack -e stage cert-status

  # Принудительно скопировать сертификаты с сервера в локальный кэш
  ./bin/supabase-stack -e stage backup-certs

  # Восстановить кэшированные сертификаты на сервер
  ./bin/supabase-stack -e stage restore-certs

  # Развернуть без кэша с принудительным перевыпуском в Let's Encrypt
  ./bin/supabase-stack -e stage setup --force-renewal
  ```

### Кэширование контейнерных образов (Dev)
Загрузка 14 контейнеров стека (~3.5 ГБ) из публичных реестров при каждом сбросе dev-машины занимает значительное время и зависит от скорости интернет-канала и доступности зеркал.

`supabase-stack` сохраняет образы в локальный каталог `cache/images/` и выполняет прямую потоковую передачу по SSH без создания промежуточных файлов на диске целевой машины:

- **Быстрое развёртывание на Dev**: При выполнении `setup` на `dev` скрипт обнаруживает кэшированные образы и загружает их через `docker load`. Передача по локальной виртуальной сети VMware занимает считанные секунды.
- **Обновление образов по требованию**: Возможность обновить образы перед развёртыванием на чистую dev-машину:
  ```bash
  # Просмотр состояния кэша образов и манифеста
  ./bin/supabase-stack -e dev image-status

  # Сохранить образы с dev-машины в локальный кэш
  ./bin/supabase-stack -e dev cache-images

  # Потоково загрузить кэшированные образы на dev-машину
  ./bin/supabase-stack -e dev load-images

  # Загрузить свежие образы из реестров и обновить локальный кэш
  ./bin/supabase-stack -e dev update-images

  # Развернуть на dev с предварительным обновлением кэша образов
  ./bin/supabase-stack -e dev setup --update-images

  # Развернуть на dev в обход кэша (скачивание из сети)
  ./bin/supabase-stack -e dev setup --skip-image-cache
  ```

---

## 19. Тестирование и проверка

Запуск автоматизированного тестового набора:
```bash
./tests/run_all.sh
```

---

## 20. Английская версия

- Англоязычная документация: [README.md](README.md)
