# Supabase Stack - Сервис развёртывания и управления Self-Hosted Supabase

Готовый к промышленной эксплуатации модульный сервис для развёртывания и полного жизненного цикла Supabase на собственных серверах: локально на VMware (Ubuntu 26.04), в облачном VPS (Ubuntu 24.04), а также на Production-окружении.

---

## Оглавление
1. [Обзор проекта](#1-обзор-проекта)
2. [Архитектура и ключевые особенности](#2-архитектура-и-ключевые-особенности)
3. [Структура репозитория](#3-структура-репозитория)
4. [Поддерживаемые операционные системы](#4-поддерживаемые-операционные-системы)
5. [Единая конфигурация](#5-единая-конфигурация)
6. [Справочник команд CLI](#6-справочник-команд-cli)
7. [Развёртывание окружений](#7-развёртывание-окружений)
   - [Развёртывание локального Dev на VMware](#развёртывание-локального-dev-на-vmware)
   - [Развёртывание Stage VPS через Jump-хост](#развёртывание-stage-vps-через-jump-хост)
8. [Безопасность: удаление прав суперпользователя](#8-безопасность-удаление-прав-суперпользователя)
9. [Кастомные шаблоны email](#9-кастомные-шаблоны-email)
10. [Протокол S3 (S3 Gateway)](#10-протокол-s3-s3-gateway)
11. [Аналитика и сбор логов (Logflare + Vector)](#11-аналитика-и-сбор-логов-logflare--vector)
12. [Тестирование и проверка](#12-тестирование-и-проверка)
13. [Резервное копирование и безопасность данных](#13-резервное-копирование-и-безопасность-данных)
14. [Устранение неполадок](#14-устранение-неполадок)
15. [Английская версия](#15-английская-версия)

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

- **Неприкосновенность оригинальных скриптов**: Исходные файлы в `supabase-master/docker/*` остаются на 100% неизменными. Все расширения подключаются на уровне слоёв Docker Compose.
- **Единый файл конфигурации**: Все параметры (IP, порты, учётные записи SSH, параметры Jump-хоста, домены, SMTP) задаются в `config/supabase-stack.conf`.
- **Поддержка всех оригинальных флагов**: Утилита `supabase-stack` полностью поддерживает все команды и флаги оригинального `run.sh` (`start`, `stop`, `restart`, `recreate`, `--except`, `status`, `logs`, `inspect`, `printenv`, `pull`, `config`, `compose-config`, `secrets`).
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
│   └── supabase-stack            # Главный исполняемый оркестратор CLI
├── lib/
│   ├── common.sh                 # Логирование, таймауты, бэкапы с миллисекундами
│   ├── config.sh                 # Парсер конфигурации и селектор профилей
│   ├── ssh.sh                    # Обертка SSH/SCP с askpass и проксированием jump-host
│   ├── docker.sh                 # Диспетчер команд Docker Compose и run.sh
│   ├── ssl.sh                    # Генератор сертификатов OpenSSL и Let's Encrypt
│   ├── templates.sh              # Развёртывание HTML-шаблонов писем для GoTrue
│   ├── superuser.sh              # Снятие прав суперпользователя и миграция схемы
│   ├── deploy.sh                 # Подготовка хоста, синхронизация и запуск стека
│   ├── verify.sh                 # Автоматизированная проверка работоспособности всех служб
│   └── hosts.sh                  # Управление локальным файлом /etc/hosts для dev
├── config/
│   ├── supabase-stack.conf.example # Шаблон конфигурации для Git (без секретов)
│   └── supabase-stack.conf       # Рабочая конфигурация с реальными данными (в .gitignore)
├── overlays/
│   └── docker-compose.custom.yml # Слой Compose для шаблонов писем и локального CA
├── templates/
│   └── email/                    # Адаптивные HTML-шаблоны писем
├── tests/
│   ├── test_cli.sh               # Тесты интерфейса командной строки
│   ├── test_config.sh            # Тесты загрузки и валидации конфигурации
│   ├── test_ssl.sh               # Тесты генерации сертификатов OpenSSL SAN
│   ├── test_ssh.sh               # Тесты подключения SSH к Dev и Stage
│   └── run_all.sh                # Запуск полного набора автотестов
├── supabase-master/              # Оригинальный репозиторий Supabase (read-only)
│   └── docker/                   # Исходные файлы docker-compose и скрипты
├── supabase-stack.sh             # Удобный симлинк на bin/supabase-stack
├── README.md                     # Документация на английском языке
└── README_RU.md                  # Документация на русском языке
```

---

## 4. Поддерживаемые операционные системы

- **Семейство Debian / Ubuntu**: Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04, Debian 11/12.
- **Семейство RHEL / CentOS**: RHEL 8/9, CentOS Stream 9, Rocky Linux 9, AlmaLinux 9, Fedora 39+.

---

## 5. Единая конфигурация

Все параметры проекта настраиваются в едином файле `config/supabase-stack.conf`. Для создания рабочего файла скопируйте шаблон:

```bash
cp config/supabase-stack.conf.example config/supabase-stack.conf
```

Пример конфигурации:
```ini
# Глобальные параметры
STACK_INSTALL_DIR="/opt/supabase-project"
STACK_COMPOSE_OVERRIDES="logs:nginx"
STACK_ENABLE_S3_PROTOCOL="true"
STACK_REMOVE_SUPERUSER="true"

# Настройки почты (Google SMTP)
SMTP_HOST="smtp.gmail.com"
SMTP_PORT="587"
SMTP_USER="winvairu@gmail.com"
SMTP_PASS="asjvvuudiyydinuz"
SMTP_ADMIN_EMAIL="winvairu@gmail.com"
SMTP_SENDER_NAME="Supabase Stack"

# Окружение dev (VMware local)
DEV_HOST="192.168.59.141"
DEV_PORT="22"
DEV_USER="local"
DEV_AUTH_METHOD="password"
DEV_PASS="Local.Com,"
DEV_DOMAIN="dev.supabase.local"
DEV_SSL_MODE="self-signed"

# Окружение stage (Cloud VPS через Jump-хост)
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

## 6. Справочник команд CLI

Все команды принимают флаг окружения `-e` или `--env` (`dev`, `stage`, `prod`). По умолчанию используется `dev`.

### Основные команды
```bash
# Проверка связи с хостом
./supabase-stack.sh -e dev check-connection
./supabase-stack.sh -e stage check-connection

# Развёртывание и инициализация
./supabase-stack.sh -e dev setup
./supabase-stack.sh -e stage setup

# Управление контейнерами
./supabase-stack.sh -e dev start
./supabase-stack.sh -e dev stop
./supabase-stack.sh -e dev restart
./supabase-stack.sh -e dev restart --except nginx
./supabase-stack.sh -e dev status
./supabase-stack.sh -e dev logs
./supabase-stack.sh -e dev logs studio

# Просмотр паролей и сгенерированных ключей API
./supabase-stack.sh -e dev secrets

# Комплексная проверка работоспособности стека
./supabase-stack.sh -e dev verify

# Настройка /etc/hosts на рабочей станции разработчика
./supabase-stack.sh -e dev hosts
./supabase-stack.sh -e dev hosts --apply
```

---

## 7. Развёртывание окружений

### Развёртывание локального Dev на VMware
1. Запустите первоначальную настройку:
   ```bash
   ./supabase-stack.sh -e dev setup
   ```
2. Добавьте домен в локальный `/etc/hosts`:
   ```bash
   sudo ./supabase-stack.sh -e dev hosts --apply
   ```
3. Откройте панель Supabase Studio:
   `https://dev.supabase.local`
   *(Логин и пароль панели отображаются по команде `./supabase-stack.sh -e dev secrets`)*.

### Развёртывание Stage VPS через Jump-хост
1. Запустите настройку через промежуточный хост:
   ```bash
   ./supabase-stack.sh -e stage setup
   ```
2. Откройте публичную панель Supabase Studio:
   `https://stage.winvai.ru`
3. Сертификат Let's Encrypt будет автоматически выписан и применён контейнером Nginx.

---

## 8. Безопасность: удаление прав суперпользователя

В соответствии с официальными рекомендациями Supabase:
1. Studio и Postgres-Meta подключаются от имени обычного пользователя `postgres`.
2. Все таблицы, представления, последовательности, функции и типы данных в схеме `public` переводятся в собственность пользователя `postgres`.
3. Команда проверки подтверждает, что суперпользователю `supabase_admin` принадлежит 0 объектов в схеме `public`:
   ```bash
   ./supabase-stack.sh -e dev remove-superuser
   ```

---

## 9. Кастомные шаблоны email

Шаблоны расположены в каталоге `templates/email/`:
- `confirmation.html` — подтверждение email при регистрации.
- `recovery.html` — сброс пароля.
- `magic_link.html` — вход без пароля по ссылке.
- `invite.html` — приглашение пользователя в проект.
- `email_change.html` — подтверждение смены email.

Шаблоны монтируются в Nginx и отдаются сервису GoTrue по внутреннему адресу `http://nginx:8088/email-templates/`.

---

## 10. Протокол S3 (S3 Gateway)

Supabase Storage предоставляет эндпоинт протокола S3 по пути `/storage/v1/s3`.

Для работы с AWS CLI:
```bash
aws configure set aws_access_key_id "<S3_PROTOCOL_ACCESS_KEY_ID>"
aws configure set aws_secret_access_key "<S3_PROTOCOL_ACCESS_KEY_SECRET>"
aws configure set default.region "stub"

aws --endpoint-url https://dev.supabase.local/storage/v1/s3 s3 ls
```

---

## 11. Аналитика и сбор логов (Logflare + Vector)

Служба аналитики Logflare и сборщик логов Vector подключены в Compose-слое `docker-compose.logs.yml`. Логи всех контейнеров автоматически передаются через сокет Docker в Vector и доступны в Supabase Studio в разделе **Logs Explorer**.

---

## 12. Тестирование и проверка

Для запуска набора автоматизированных тестов выполните:
```bash
bash tests/run_all.sh
```

---

## 13. Резервное копирование и безопасность данных

При любых модификациях конфигурационных файлов скрипты проекта автоматически создают резервную копию с точностью до миллисекунд по шаблону:
`<имя_файла>.bak.YYYYMMDD_HHMMSS_mmm`

Файлы `.env`, пароли и секретные ключи автоматически исключены из Git благодаря правилам `.gitignore`.

---

## 14. Устранение неполадок

- **Таймауты SSH**: убедитесь, что промежуточный Jump-хост (`192.168.59.134`) включён и доступен по порту 22.
- **Ошибка 502 Bad Gateway в Nginx**: проверьте статус сервисов командой `./supabase-stack.sh -e <env> status`.
- **Сертификат Let's Encrypt не выдаётся**: проверьте, что DNS-запись домена указывает на публичный IP вашего VPS (`95.174.95.249`) и порты 80 и 443 не заблокированы брандмауэром.

---

## 15. Английская версия

Официальная англоязычная документация доступна в [README.md](README.md).
