# Supabase Stack - Сервис развёртывания и управления Self-Hosted Supabase

Готовый к промышленной эксплуатации модульный сервис для развёртывания и полного жизненного цикла Supabase на собственных серверах: локально на VMware (Ubuntu 26.04), в облачном VPS (Ubuntu 24.04), а также на Production-окружении.

---

## Оглавление
1. [Обзор проекта](#1-обзор-проекта)
2. [Архитектура и ключевые особенности](#2-архитектура-и-ключевые-особенности)
3. [Структура репозитория](#3-структура-репозитория)
4. [Поддерживаемые операционные системы](#4-поддерживаемые-операционные-системы)
5. [Единая конфигурация](#5-единая-конфигурация)
6. [Справочник команд CLI и флагов оригинальных скриптов](#6-справочник-команд-cli-и-флагов-оригинальных-скриптов)
7. [Маскирование секретов в терминале](#7-маскирование-секретов-в-терминале)
8. [Доступ к Supabase Studio из браузера Windows 11](#8-доступ-к-supabase-studio-из-браузера-windows-11)
9. [Получение логина и пароля Studio](#9-получение-логина-и-пароля-studio)
10. [Развёртывание окружений](#10-развёртывание-окружений)
    - [Развёртывание локального Dev на VMware](#развёртывание-локального-dev-на-vmware)
    - [Развёртывание Stage VPS через Jump-хост](#развёртывание-stage-vps-через-jump-хост)
11. [Безопасность: удаление прав суперпользователя](#11-безопасность-удаление-прав-суперпользователя)
12. [Кастомные шаблоны email](#12-кастомные-шаблоны-email)
13. [Протокол S3 (S3 Gateway)](#13-протокол-s3-s3-gateway)
14. [Аналитика и сбор логов (Logflare + Vector)](#14-аналитика-и-сбор-логов-logflare--vector)
15. [Тестирование и проверка](#15-тестирование-и-проверка)
16. [Английская версия](#16-английская-версия)

---

## 1. Обзор проекта

Supabase Stack предоставляет автоматизированный и воспроизводимый процесс развёртывания официального стека Supabase Docker. Проект строго соблюдает неизменяемость оригинальных файлов поставщика (`supabase-master/docker/*`) и управляет сервисами через систему Docker Compose overlays (`COMPOSE_FILE`) и конфигурационный файл.

### Сводка по окружениям
| Окружение | Хост / Инфраструктура | Домен | SSL / TLS сертификат | Шлюз API |
|:---|:---|:---|:---|:---|
| **dev** | VMware Local (Ubuntu 26.04) | `dev.supabase.local` | Самоподписанный SAN (OpenSSL Local CA) | Envoy (8000) через Nginx (443) |
| **stage** | Облачный VPS (Ubuntu 24.04) | `stage.winvai.ru` | Let's Encrypt (автоматический ACME HTTP-01) | Envoy (8000) через Nginx (443) |
| **prod** | Облачный VPS (Production) | `prod.winvai.ru` | Let's Encrypt (автоматический ACME HTTP-01) | Envoy (8000) через Nginx (443) |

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
│   ├── walkthrough.md            # Отчет о тестировании и верификации
│   ├── prompt.md                 # Каноническая спецификация промпта на английском
│   └── prompt_ru.md              # Каноническая спецификация промпта на русском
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

- **Debian / Ubuntu**: Debian 11+, Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04.
- **RHEL / Fedora**: RHEL 8+, CentOS Stream 9, Rocky Linux 9, AlmaLinux 9, Fedora 39+.

### Зависимости локальной машины
- `bash` (v4.4+)
- `ssh`, `scp` (клиент OpenSSH)
- `curl`, `jq`
- `openssl` (v1.1+)

---

## 5. Единая конфигурация

1. Создайте рабочий конфигурационный файл из примера:
   ```bash
   cp config/supabase-stack.conf.example config/supabase-stack.conf
   ```
2. Заполните параметры хостов, учетных данных и почты в `config/supabase-stack.conf`:

```ini
# Глобальные параметры
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"

# Настройки SMTP (Google SMTP)
SMTP_HOST="smtp.gmail.com"
SMTP_PORT="587"
SMTP_USER="winvairu@gmail.com"
SMTP_PASS="asjvvuudiyydinuz"
SMTP_ADMIN_EMAIL="winvairu@gmail.com"
SMTP_SENDER_NAME="Supabase Stack"

# Dev (локальная машина VMware)
DEV_HOST="192.168.59.141"
DEV_PORT="22"
DEV_USER="local"
DEV_AUTH_METHOD="password"
DEV_PASS="Local.Com,"
DEV_DOMAIN="dev.supabase.local"
DEV_SSL_MODE="self-signed"

# Stage (облачный VPS через Jump-хост)
STAGE_HOST="95.174.95.249"
STAGE_PORT="22"
STAGE_USER="stage-user"
STAGE_AUTH_METHOD="key"
STAGE_SSH_KEY="~/.ssh/id_ed25519"
STAGE_JUMP_HOST="test-2404@192.168.59.134"
STAGE_JUMP_PASS="Test.Com,"
STAGE_DOMAIN="stage.winvai.ru"
STAGE_SSL_MODE="letsencrypt"
```

---

## 6. Справочник команд CLI и флагов оригинальных скриптов

Все команды поддерживают выбор окружения через `-e, --env <dev|stage|prod>` (по умолчанию `dev`) и пользовательский конфиг `-c, --config <file>`.

### Развёртывание и жизненный цикл
| Команда | Описание | Поддерживаемые флаги |
|:---|:---|:---|
| `setup` | Подготовка хоста, синхронизация файлов, генерация ключей и запуск | `--skip-deps`, `--with-aws`, `-p\|--project-dir <dir>`, `-y\|--yes` |
| `start` / `up` | Запуск всех сервисов (`docker compose up -d --wait`) | Нет |
| `stop` / `down` | Остановка всех сервисов (`docker compose down`) | Нет |
| `restart` | Перезапуск стека или отдельных контейнеров | `[сервисы...]`, `--except <сервис>...` |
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
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Add -IpAddress 192.168.59.141 -HostNames dev.supabase.local, dev.localhost
```

**Отмена / удаление сопоставления доменов (с автоматическим бэкапом):**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Remove -HostNames dev.supabase.local, dev.localhost
```

**Восстановление файла hosts из последней резервной копии:**
```powershell
powershell.exe -ExecutionPolicy Bypass -File .\scripts\Manage-HostsFile.ps1 -Restore
```

*Быстрый однострочный вариант (без сохранения бэкапа):*
```powershell
Add-Content -Path "$env:SystemRoot\System32\drivers\etc\hosts" -Value "`n192.168.59.141 dev.supabase.local dev.localhost"
```

Проверьте сетевую связность по HTTPS:
```powershell
Test-NetConnection -ComputerName dev.supabase.local -Port 443
```

### Шаг 2: Установка Dev Root CA (устраняет предупреждения браузера)
Экспортируйте корневой сертификат локального CA с dev машины:
```bash
./supabase-stack.sh -e dev export-dev-ca
```

Установите сертификат в доверенные корневые центры сертификации Windows 11 (PowerShell от Администратора):
```powershell
Import-Certificate -FilePath "\\wsl.localhost\Ubuntu-26.04\home\antigravity\.gemini\antigravity\worktrees\supabase-stack\mask_secrets_supabase_flags\config\dev-root-ca.crt" -CertStoreLocation Cert:\LocalMachine\Root
```

### Шаг 3: Открытие Studio в браузере
Перейдите по адресу:
```text
https://dev.supabase.local/
```
*(Также доступно прямое открытие по IP-адресу: `https://192.168.59.141/`)*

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
Target Host:    192.168.59.141 (Port: 443 / HTTPS)
Studio URL:     https://dev.supabase.local/
Direct IP URL:  https://192.168.59.141/ (Subject to SAN certificate)
Username:       supabase
Password:       adbc1f4b227f69f824b87e261d35c061
================================================================================
```

Для окружения Stage VPS:
```bash
./supabase-stack.sh -e stage --studio-credentials
```

---

## 10. Развёртывание окружений

### Развёртывание локального Dev на VMware
```bash
./supabase-stack.sh -e dev setup
```

### Развёртывание Stage VPS через Jump-хост
```bash
./supabase-stack.sh -e stage setup
```

### Проверка работоспособности (Health Probes)
Выполните сквозную проверку всех 14 сервисов стека:
```bash
./supabase-stack.sh -e dev verify
./supabase-stack.sh -e stage verify
```

---

## 11. Безопасность: удаление прав суперпользователя

В строгом соответствии с рекомендациями безопасности Supabase:
1. Supabase Studio и Postgres-Meta подключаются под стандартным пользователем `postgres` вместо `supabase_admin`:
   - `POSTGRES_USER_READ_WRITE=postgres`
   - `PG_META_DB_USER=postgres`
2. Все объекты схемы `public` (таблицы, представления, функции, типы) переназначаются от `supabase_admin` к `postgres`.
3. Модуль верификации автоматически подтверждает, что `supabase_admin` владеет ровно `0` объектов в схеме `public`.

---

## 12. Кастомные шаблоны email

Адаптивные HTML-шаблоны раздаются внутренним HTTP-сервером Nginx (`http://nginx:8088/email-templates/`) и подключены к GoTrue:
- `confirmation.html` - подтверждение регистрации
- `recovery.html` - сброс пароля
- `magic_link.html` - вход по волшебной ссылке
- `invite.html` - приглашение пользователя
- `email_change.html` - подтверждение смены адреса

---

## 13. Протокол S3 (S3 Gateway)

Хранилище Supabase Storage предоставляет шлюз AWS S3 по адресу `/storage/v1/s3` с поддержкой подписи SigV4.

Пример работы через AWS CLI:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://dev.supabase.local/storage/v1/s3 s3 ls
```

---

## 14. Аналитика и сбор логов (Logflare + Vector)

Стек включает готовый контур наблюдаемости:
- `analytics`: Logflare сервер для сбора событий
- `vector`: сборщик системных логов Docker и передача в Logflare
- Logs Explorer в Supabase Studio: отображение логов базы данных, аутентификации и API

---

## 15. Локальное кэширование и ускорение тестирования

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

## 16. Тестирование и проверка

Запуск автоматизированного тестового набора:
```bash
./tests/run_all.sh
```

---

## 17. Английская версия

- Англоязычная документация: [README.md](README.md)
- Канонический промпт агента (English): [prompt.md](prompt.md)
- Промпт агента (Russian): [prompt_ru.md](prompt_ru.md)
