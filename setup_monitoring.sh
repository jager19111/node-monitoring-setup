#!/bin/bash

# =============================================
# КОНФИГУРАЦИЯ
# =============================================
GRAFANA_SERVER_IP="100.110.136.213"
INSTANCE_NAME=""

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# =============================================
# ФУНКЦИИ
# =============================================

print_step() {
    echo -e "${BLUE}[ШАГ $1]${NC} $2"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}!${NC} $1"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_error "Этот скрипт должен запускаться с правами root"
        exit 1
    fi
}

check_internet() {
    print_step "0" "Проверка подключения к интернету"
    if ! ping -c 1 -W 3 google.com &> /dev/null; then
        if ! ping -c 1 -W 3 8.8.8.8 &> /dev/null; then
            print_error "Нет подключения к интернету"
            exit 1
        fi
    fi
    print_success "Подключение к интернету установлено"
}

get_instance_name() {
    echo
    print_warning "Введите название инстанса (сервера Remnawave ноды)"
    print_warning "Это название будет отображаться в Grafana"
    echo
    print_info "Текущее имя хоста: $(hostname)"
    print_info "Нажмите Enter для использования имени хоста или введите новое название"
    echo
    
    while true; do
        read -p "Название инстанса [по умолчанию: $(hostname)]: " INSTANCE_NAME
        
        # Если нажали Enter, используем hostname
        if [[ -z "$INSTANCE_NAME" ]]; then
            INSTANCE_NAME=$(hostname)
        fi
        
        # Удаляем лишние пробелы
        INSTANCE_NAME=$(echo "$INSTANCE_NAME" | xargs)
        
        if [[ -n "$INSTANCE_NAME" ]]; then
            print_success "Установлено название инстанса: $INSTANCE_NAME"
            break
        else
            print_error "Название инстанса не может быть пустым"
            print_warning "Пожалуйста, введите название инстанса"
            echo
        fi
    done
}

# =============================================
# ОСНОВНОЙ СКРИПТ
# =============================================

clear
echo "============================================="
echo "  Установка и настройка мониторинга"
echo "  Grafana сервер: $GRAFANA_SERVER_IP"
echo "============================================="
echo

# Проверки
check_root
check_internet
get_instance_name

# =============================================
# ШАГ 1: Создание директорий и загрузка утилит
# =============================================
print_step "1" "Создание директорий и загрузка утилит мониторинга"

# Создание директорий
mkdir -p /opt/monitoring/{cadvisor,nodeexporter,vmagent/conf.d}
if [ $? -eq 0 ]; then
    print_success "Директории созданы успешно"
else
    print_error "Ошибка создания директорий"
    exit 1
fi

# Загрузка и настройка cAdvisor
cd /opt/monitoring/cadvisor
print_step "1.1" "Установка cAdvisor"
if wget -q https://github.com/google/cadvisor/releases/download/v0.53.0/cadvisor-v0.53.0-linux-amd64; then
    mv cadvisor-v0.53.0-linux-amd64 cadvisor
    chmod +x cadvisor
    print_success "cAdvisor установлен успешно"
else
    print_error "Ошибка загрузки cAdvisor"
    exit 1
fi

# Загрузка и настройка node_exporter
cd /opt/monitoring/nodeexporter
print_step "1.2" "Установка node_exporter"
if wget -q https://github.com/prometheus/node_exporter/releases/download/v1.9.1/node_exporter-1.9.1.linux-amd64.tar.gz; then
    tar -xvf node_exporter-1.9.1.linux-amd64.tar.gz
    cd node_exporter-1.9.1.linux-amd64
    mv node_exporter /opt/monitoring/nodeexporter/
    cd ..
    chmod +x node_exporter
    rm -f node_exporter-1.9.1.linux-amd64.tar.gz
    rm -rf node_exporter-1.9.1.linux-amd64
    print_success "node_exporter установлен успешно"
else
    print_error "Ошибка загрузки node_exporter"
    exit 1
fi

# Загрузка и настройка vmagent
cd /opt/monitoring/vmagent
print_step "1.3" "Установка vmagent"
if wget -q https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/v1.123.0/vmutils-linux-amd64-v1.123.0.tar.gz; then
    tar -xvf vmutils-linux-amd64-v1.123.0.tar.gz
    mv vmagent-prod vmagent
    # Удаляем все файлы кроме vmagent
    find . ! -name 'vmagent' -type f -delete
    chmod +x vmagent
    print_success "vmagent установлен успешно"
else
    print_error "Ошибка загрузки vmagent"
    exit 1
fi

cd /

# =============================================
# ШАГ 2: Создание конфигурационных файлов
# =============================================
print_step "2" "Создание конфигурационных файлов"

# Создание основного конфига vmagent
print_step "2.1" "Создание файла конфигурации vmagent"
cat > /opt/monitoring/vmagent/scrape.yml << EOF
scrape_config_files:
  - "/opt/monitoring/vmagent/conf.d/*.yml"

global:
  scrape_interval: 15s
EOF

if [ $? -eq 0 ]; then
    print_success "Конфиг scrape.yml создан успешно"
else
    print_error "Ошибка создания конфига scrape.yml"
    exit 1
fi

# Создание конфига для cAdvisor
print_step "2.2" "Создание конфига для cAdvisor"
cat > /opt/monitoring/vmagent/conf.d/cadvisor.yml << EOF
- job_name: integrations/cAdvisor
  scrape_interval: 15s
  static_configs:
    - targets: ['localhost:9101']
      labels:
        instance: "$INSTANCE_NAME"
EOF

if [ $? -eq 0 ]; then
    print_success "Конфиг cadvisor.yml создан успешно"
else
    print_error "Ошибка создания конфига cadvisor.yml"
    exit 1
fi

# Создание конфига для node_exporter
print_step "2.3" "Создание конфига для node_exporter"
cat > /opt/monitoring/vmagent/conf.d/nodeexporter.yml << EOF
- job_name: integrations/node_exporter
  scrape_interval: 15s
  static_configs:
    - targets: ['localhost:9100']
      labels:
        instance: "$INSTANCE_NAME"
EOF

if [ $? -eq 0 ]; then
    print_success "Конфиг nodeexporter.yml создан успешно"
else
    print_error "Ошибка создания конфига nodeexporter.yml"
    exit 1
fi

# =============================================
# ШАГ 3: Создание systemd служб
# =============================================
print_step "3" "Создание systemd служб"

# Создание службы для cAdvisor
print_step "3.1" "Создание службы cadvisor.service"
cat > /etc/systemd/system/cadvisor.service << EOF
[Unit]
Description=cAdvisor
Wants=network-online.target
After=network-online.target

[Service]
User=root
Group=root
Type=simple
ExecStart=/opt/monitoring/cadvisor/cadvisor \\
        -listen_ip=127.0.0.1 \\
        -logtostderr \\
        -port=9101 \\
        -docker_only=true
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

if [ $? -eq 0 ]; then
    print_success "Служба cadvisor.service создана успешно"
else
    print_error "Ошибка создания службы cadvisor.service"
    exit 1
fi

# Создание службы для node_exporter
print_step "3.2" "Создание службы nodeexporter.service"
cat > /etc/systemd/system/nodeexporter.service << EOF
[Unit]
Description=Node Exporter
Wants=network-online.target
After=network-online.target

[Service]
User=root
Group=root
Type=simple
ExecStart=/opt/monitoring/nodeexporter/node_exporter --web.listen-address=127.0.0.1:9100
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

if [ $? -eq 0 ]; then
    print_success "Служба nodeexporter.service создана успешно"
else
    print_error "Ошибка создания службы nodeexporter.service"
    exit 1
fi

# Создание службы для vmagent
print_step "3.3" "Создание службы vmagent.service"
cat > /etc/systemd/system/vmagent.service << EOF
[Unit]
Description=VictoriaMetrics Agent
Wants=network-online.target
After=network-online.target

[Service]
User=root
Group=root
Type=simple
ExecStart=/opt/monitoring/vmagent/vmagent \\
      -httpListenAddr=127.0.0.1:8429 \\
      -promscrape.config=/opt/monitoring/vmagent/scrape.yml \\
      -promscrape.configCheckInterval=60s \\
      -remoteWrite.url=http://$GRAFANA_SERVER_IP:8428/api/v1/write
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

if [ $? -eq 0 ]; then
    print_success "Служба vmagent.service создана успешно"
else
    print_error "Ошибка создания службы vmagent.service"
    exit 1
fi

# =============================================
# ШАГ 4: Запуск служб
# =============================================
print_step "4" "Запуск и настройка служб"

# Перезагрузка демона systemd
print_step "4.1" "Перезагрузка демона systemd"
systemctl daemon-reload
if [ $? -eq 0 ]; then
    print_success "Демон systemd перезагружен"
else
    print_error "Ошибка перезагрузки демона systemd"
    exit 1
fi

# Включение служб в автозагрузку
print_step "4.2" "Включение служб в автозагрузку"
systemctl enable cadvisor nodeexporter vmagent
if [ $? -eq 0 ]; then
    print_success "Службы добавлены в автозагрузку"
else
    print_error "Ошибка включения служб в автозагрузку"
    exit 1
fi

# Запуск служб
print_step "4.3" "Запуск служб"
systemctl start cadvisor nodeexporter vmagent
if [ $? -eq 0 ]; then
    print_success "Службы запущены успешно"
else
    print_error "Ошибка запуска служб"
    exit 1
fi

# =============================================
# ШАГ 5: Проверка статуса служб
# =============================================
print_step "5" "Проверка статуса служб"

echo
print_warning "Статус служб:"

check_service() {
    local service_name=$1
    local status=$(systemctl is-active $service_name)
    if [ "$status" = "active" ]; then
        echo -e "${GREEN}✓${NC} $service_name: $status"
    else
        echo -e "${RED}✗${NC} $service_name: $status"
        return 1
    fi
}

check_service cadvisor
check_service nodeexporter
check_service vmagent

echo
print_warning "Для просмотра подробного статуса выполните:"
echo "systemctl status cadvisor"
echo "systemctl status nodeexporter" 
echo "systemctl status vmagent"

# =============================================
# ЗАВЕРШЕНИЕ
# =============================================
echo
echo "============================================="
echo -e "${GREEN}Установка завершена успешно!${NC}"
echo "============================================="
echo
echo "Информация о сервисах:"
echo -e "${BLUE}cAdvisor:${NC}    http://localhost:9101"
echo -e "${BLUE}node_exporter:${NC} http://localhost:9100" 
echo -e "${BLUE}vmagent:${NC}      http://localhost:8429"
echo
echo -e "Данные отправляются на сервер Grafana: ${YELLOW}$GRAFANA_SERVER_IP${NC}"
echo -e "Название инстанса: ${YELLOW}$INSTANCE_NAME${NC}"
echo
print_warning "Не забудьте открыть порты в фаерволе если это необходимо!"
