#!/bin/bash

################################################################################
# Harbor 自动安装脚本
# 适用于: BigCloud Enterprise Linux / CentOS / RHEL / Ubuntu
# 版本: 2.0
# 作者: 5372604@qq.com
# 日期: 2025-11-07
#
# 使用方法:
#   方式1 (离线安装): ./harbor_install.sh /path/to/harbor-offline-installer-vX.X.X.tgz
#   方式2 (在线下载): ./harbor_install.sh  (交互式输入下载地址)
#   方式3 (仅卸载): ./harbor_install.sh --uninstall
#
# 注意事项:
# 1. 需要预先安装 Docker 和 Docker Compose
# 2. 支持本地离线安装包或在线下载
# 3. 自签证书有效期为 10 年
# 4. 支持覆盖安装，会自动清理旧版本
#
# Harbor 架构说明:
# Harbor 使用 nginx 容器作为反向代理和入口网关，架构如下：
#   外部请求 → nginx容器(端口映射) → 内部服务(Docker网络)
#                                   ├─ harbor-core
#                                   ├─ harbor-portal
#                                   ├─ registry
#                                   └─ ...
#
# 端口说明:
# - harbor.yml 中的 http.port/https.port 是 **宿主机映射端口**，可以任意修改
# - Harbor 内部服务使用 Docker 网络通信，使用容器内部端口（固定），不受影响
# - 修改外部端口（如 80→8080）**不会影响** Harbor 内部服务之间的通信
# - 即使 80 端口被占用，也可以安全地将 HTTP 改为 8080 等其他端口
################################################################################

set -e  # 遇到错误立即退出

# 日志函数 (简化版)
log_info() {
    echo "[INFO] $1"
}

log_warn() {
    echo "[WARN] $1"
}

log_error() {
    echo "[ERROR] $1"
}

# sed 转义函数 - 转义特殊字符 &, \, /, $
sed_escape() {
    printf '%s\n' "$1" | sed 's/[&/\$]/\\&/g'
}

# 检查端口是否被占用
check_port() {
    local port=$1
    if netstat -tuln 2>/dev/null | grep -q ":$port " || ss -tuln 2>/dev/null | grep -q ":$port "; then
        return 0  # 端口被占用
    else
        return 1  # 端口空闲
    fi
}

# 检查已有安装
check_existing_installation() {
    log_info "检查已有 Harbor 安装..."

    EXISTING_INSTALL=false

    # 检查安装目录
    if [ -d "/opt/harbor/harbor" ]; then
        EXISTING_INSTALL=true
        log_warn "检测到已存在的 Harbor 安装: /opt/harbor/harbor"
    fi

    # 检查运行中的容器
    if docker compose -f /opt/harbor/harbor/docker-compose.yml ps 2>/dev/null | grep -q "Up" 2>/dev/null; then
        EXISTING_INSTALL=true
        log_warn "检测到运行中的 Harbor 容器"
    fi

    if [ "$EXISTING_INSTALL" = true ]; then
        echo ""
        echo "=========================================="
        echo "检测到已有 Harbor 安装"
        echo "=========================================="
        echo ""
        echo "覆盖安装将会："
        echo "  1. 停止并删除所有 Harbor 容器"
        echo "  2. 删除旧的配置文件和证书"
        echo "  3. 清理安装目录 /opt/harbor/harbor"
        echo "  4. 可选：清理或保留数据目录"
        echo ""
        read -p "是否继续覆盖安装? [y/N]: " CONFIRM_REINSTALL

        if [[ ! "$CONFIRM_REINSTALL" =~ ^[Yy]$ ]]; then
            log_error "安装已取消"
            exit 0
        fi

        cleanup_old_installation
    else
        log_info "未检测到已有安装，继续全新安装"
    fi
}

# 清理旧安装
cleanup_old_installation() {
    log_info "开始清理旧的 Harbor 安装..."

    # 1. 停止并删除容器
    if [ -f "/opt/harbor/harbor/docker-compose.yml" ]; then
        log_info "停止 Harbor 服务..."
        cd /opt/harbor/harbor
        docker compose down -v 2>/dev/null || true

        # 确保容器已停止
        sleep 3

        log_info "Harbor 容器已停止"
    fi

    # 2. 尝试从旧配置读取数据目录
    OLD_DATA_DIR=""
    if [ -f "/opt/harbor/harbor/harbor.yml" ]; then
        OLD_DATA_DIR=$(grep '^data_volume:' /opt/harbor/harbor/harbor.yml 2>/dev/null | awk '{print $2}')
    fi

    # 询问是否保留数据
    echo ""
    log_warn "数据目录处理选项："
    echo "  1. 保留数据目录（升级场景，保留镜像和数据库）"
    echo "  2. 清空数据目录（全新安装，删除所有数据）"
    if [ -n "$OLD_DATA_DIR" ]; then
        echo "  检测到旧数据目录: $OLD_DATA_DIR"
    fi
    echo ""
    read -p "请选择 [1/2，默认: 1]: " DATA_CHOICE
    DATA_CHOICE=${DATA_CHOICE:-1}

    if [ "$DATA_CHOICE" = "2" ]; then
        if [ -n "$OLD_DATA_DIR" ] && [ -d "$OLD_DATA_DIR" ]; then
            log_warn "即将删除数据目录: $OLD_DATA_DIR"
            read -p "确认删除所有数据? [yes/NO]: " CONFIRM_DELETE
            if [ "$CONFIRM_DELETE" = "yes" ]; then
                rm -rf "$OLD_DATA_DIR"
                log_info "数据目录已删除"
            else
                log_info "跳过删除数据目录"
            fi
        fi
    else
        log_info "数据目录将被保留（如果存在）"
    fi

    # 3. 删除旧的安装文件
    log_info "删除旧的安装文件..."

    # 删除 Harbor 程序目录
    if [ -d "/opt/harbor/harbor" ]; then
        rm -rf /opt/harbor/harbor
        log_info "已删除 /opt/harbor/harbor"
    fi

    # 删除旧证书
    if [ -d "/opt/harbor/cert" ]; then
        rm -rf /opt/harbor/cert
        log_info "已删除旧证书"
    fi

    # 4. 清理 Docker 证书目录中的旧证书（需要重新配置）
    log_info "将在安装过程中重新配置 Docker 证书"

    # 5. 可选：清理未使用的 Harbor 镜像
    echo ""
    read -p "是否清理旧的 Harbor Docker 镜像? [y/N]: " CLEANUP_IMAGES
    if [[ "$CLEANUP_IMAGES" =~ ^[Yy]$ ]]; then
        log_info "清理 Harbor 相关镜像..."
        docker images | grep goharbor | awk '{print $3}' | xargs -r docker rmi -f 2>/dev/null || true
        log_info "镜像清理完成"
    fi

    echo ""
    log_info "旧安装清理完成，准备开始全新安装"
    echo ""
}

# 检查是否为 root 用户
check_root() {
    if [ "$EUID" -ne 0 ]; then
        log_error "请使用 root 用户运行此脚本"
        exit 1
    fi
}

# 检查参数并获取安装包
check_args() {
    INSTALL_DIR="/opt/harbor"

    # 如果提供了命令行参数，使用本地文件
    if [ $# -eq 1 ]; then
        HARBOR_PACKAGE="$1"

        if [ ! -f "$HARBOR_PACKAGE" ]; then
            log_error "安装包不存在: $HARBOR_PACKAGE"
            exit 1
        fi

        # 检查文件扩展名
        if [[ ! "$HARBOR_PACKAGE" =~ \.tgz$ ]] && [[ ! "$HARBOR_PACKAGE" =~ \.tar\.gz$ ]]; then
            log_error "安装包格式错误，必须是 .tgz 或 .tar.gz 文件"
            exit 1
        fi

        # 转换为绝对路径，避免 cd 后找不到文件
        HARBOR_PACKAGE=$(readlink -f "$HARBOR_PACKAGE" 2>/dev/null || realpath "$HARBOR_PACKAGE" 2>/dev/null || echo "$(cd "$(dirname "$HARBOR_PACKAGE")" && pwd)/$(basename "$HARBOR_PACKAGE")")

        log_info "使用本地安装包: $HARBOR_PACKAGE"
        INSTALL_MODE="local"
    else
        # 交互式模式：选择本地文件或在线下载
        echo ""
        echo "=========================================="
        echo "Harbor 安装包获取方式"
        echo "=========================================="
        echo "1. 本地文件 (已下载的离线安装包)"
        echo "2. 在线下载 (提供下载地址)"
        echo ""
        read -p "请选择 [1/2]: " INSTALL_CHOICE

        if [ "$INSTALL_CHOICE" = "1" ]; then
            # 本地文件模式
            read -p "请输入安装包完整路径: " HARBOR_PACKAGE

            if [ ! -f "$HARBOR_PACKAGE" ]; then
                log_error "安装包不存在: $HARBOR_PACKAGE"
                exit 1
            fi

            if [[ ! "$HARBOR_PACKAGE" =~ \.tgz$ ]] && [[ ! "$HARBOR_PACKAGE" =~ \.tar\.gz$ ]]; then
                log_error "安装包格式错误，必须是 .tgz 或 .tar.gz 文件"
                exit 1
            fi

            # 转换为绝对路径
            HARBOR_PACKAGE=$(readlink -f "$HARBOR_PACKAGE" 2>/dev/null || realpath "$HARBOR_PACKAGE" 2>/dev/null || echo "$(cd "$(dirname "$HARBOR_PACKAGE")" && pwd)/$(basename "$HARBOR_PACKAGE")")

            log_info "使用本地安装包: $HARBOR_PACKAGE"
            INSTALL_MODE="local"

        elif [ "$INSTALL_CHOICE" = "2" ]; then
            # 在线下载模式
            echo ""
            echo "请输入 Harbor 安装包下载地址"
            echo "示例:"
            echo "  - GitHub: https://github.com/goharbor/harbor/releases/download/v2.14.0/harbor-offline-installer-v2.14.0.tgz"
            echo "  - 自定义地址: http://your-server.com/harbor-offline-installer-v2.14.0.tgz"
            echo ""
            read -p "下载地址: " DOWNLOAD_URL

            if [ -z "$DOWNLOAD_URL" ]; then
                log_error "下载地址不能为空"
                exit 1
            fi

            # 从 URL 提取文件名
            HARBOR_FILENAME=$(basename "$DOWNLOAD_URL")
            HARBOR_PACKAGE="$INSTALL_DIR/$HARBOR_FILENAME"

            log_info "将从以下地址下载: $DOWNLOAD_URL"
            log_info "保存到: $HARBOR_PACKAGE"
            INSTALL_MODE="download"
        else
            log_error "无效的选择"
            exit 1
        fi
    fi
}

# 获取配置信息
get_config() {
    log_info "收集配置信息..."

    # 获取服务器 IP
    SERVER_IP=$(ip addr show | grep 'inet ' | grep -v '127.0.0.1' | head -1 | awk '{print $2}' | cut -d/ -f1)

    echo ""
    echo "=========================================="
    echo "Harbor 配置"
    echo "=========================================="
    read -p "Harbor 访问地址 (IP或域名) [默认: $SERVER_IP]: " INPUT_IP
    HARBOR_HOST=${INPUT_IP:-$SERVER_IP}

    # HTTPS 端口配置
    echo ""
    log_info "HTTPS 端口配置"
    while true; do
        read -p "HTTPS 端口 [默认: 443]: " HTTPS_PORT
        HTTPS_PORT=${HTTPS_PORT:-443}

        if check_port "$HTTPS_PORT"; then
            log_warn "端口 $HTTPS_PORT 已被占用！"
            read -p "是否继续使用此端口? [y/N]: " CONTINUE_HTTPS
            if [[ "$CONTINUE_HTTPS" =~ ^[Yy]$ ]]; then
                log_warn "将使用已占用的端口 $HTTPS_PORT（请确保该服务可以停止）"
                break
            fi
        else
            log_info "端口 $HTTPS_PORT 可用"
            break
        fi
    done

    # HTTP 端口配置（可选）
    echo ""
    log_info "HTTP 配置"
    echo "说明：Harbor 可以同时提供 HTTP 和 HTTPS 访问"
    echo "      修改端口不会影响 Harbor 内部服务通信"

    # 先检查 80 端口是否被占用
    HTTP_PORT_OCCUPIED=false
    if check_port 80; then
        HTTP_PORT_OCCUPIED=true
        echo ""
        log_warn "检测到 80 端口已被占用（可能是 nginx 或其他 Web 服务）"
        echo "占用该端口的进程："
        lsof -i :80 2>/dev/null | head -5 || netstat -tuln | grep ":80 "
    fi

    echo ""
    if [ "$HTTP_PORT_OCCUPIED" = true ]; then
        # 80 端口被占用的情况
        log_info "HTTP 端口选项："
        echo "  1. 使用其他端口（如 8080，推荐）"
        echo "  2. 禁用 HTTP（仅使用 HTTPS）"
        echo ""
        read -p "请选择 [1/2，默认: 1]: " HTTP_CHOICE
        HTTP_CHOICE=${HTTP_CHOICE:-1}

        if [ "$HTTP_CHOICE" = "1" ]; then
            ENABLE_HTTP=true
            # 自动寻找可用端口
            SUGGESTED_PORT=8080
            for port in 8080 8081 8082 8888; do
                if ! check_port "$port"; then
                    SUGGESTED_PORT=$port
                    break
                fi
            done

            while true; do
                read -p "HTTP 端口 [推荐: $SUGGESTED_PORT]: " HTTP_PORT
                HTTP_PORT=${HTTP_PORT:-$SUGGESTED_PORT}

                if check_port "$HTTP_PORT"; then
                    log_warn "端口 $HTTP_PORT 已被占用，请选择其他端口"
                else
                    log_info "端口 $HTTP_PORT 可用"
                    break
                fi
            done
        else
            ENABLE_HTTP=false
            HTTP_PORT=80
            log_info "HTTP 已禁用，仅使用 HTTPS"
        fi
    else
        # 80 端口空闲的情况
        read -p "是否启用 HTTP 访问 (80端口)? [Y/n]: " ENABLE_HTTP_INPUT
        ENABLE_HTTP_INPUT=${ENABLE_HTTP_INPUT:-Y}

        if [[ "$ENABLE_HTTP_INPUT" =~ ^[Yy]$ ]]; then
            ENABLE_HTTP=true
            HTTP_PORT=80
            log_info "HTTP 已启用，使用 80 端口"
        else
            ENABLE_HTTP=false
            HTTP_PORT=80
            log_info "HTTP 已禁用，仅使用 HTTPS"
        fi
    fi

    # 管理员密码
    echo ""
    read -sp "Harbor 管理员密码 [默认: Harbor12345]: " ADMIN_PASSWORD
    echo ""
    ADMIN_PASSWORD=${ADMIN_PASSWORD:-Harbor12345}

    # 数据目录
    read -p "Harbor 数据目录 [默认: /data]: " DATA_DIR
    DATA_DIR=${DATA_DIR:-/data}

    echo ""
    echo "=========================================="
    echo "配置确认:"
    echo "Harbor 地址: $HARBOR_HOST"
    echo "HTTPS 端口: $HTTPS_PORT"
    if [ "$ENABLE_HTTP" = true ]; then
        echo "HTTP 端口: $HTTP_PORT (已启用)"
    else
        echo "HTTP: 已禁用"
    fi
    echo "数据目录: $DATA_DIR"
    echo "=========================================="
    echo ""

    read -p "确认配置并继续? [y/N]: " CONFIRM
    if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
        log_error "安装已取消"
        exit 0
    fi
}

# 检查 Docker
check_docker() {
    log_info "检查 Docker..."

    if ! command -v docker &> /dev/null; then
        log_error "Docker 未安装"
        exit 1
    fi

    if ! systemctl is-active --quiet docker; then
        log_info "启动 Docker..."
        systemctl start docker
        systemctl enable docker
    fi

    log_info "Docker 运行正常"
}

# 检查 Docker Compose
check_docker_compose() {
    log_info "检查 Docker Compose..."

    # 优先检查 docker compose (插件模式)
    if docker compose version &> /dev/null 2>&1; then
        COMPOSE_VERSION=$(docker compose version --short 2>/dev/null || echo "installed")
        log_info "Docker Compose 已安装: $COMPOSE_VERSION"
        return 0
    fi

    # 兼容旧版 docker-compose
    if command -v docker-compose &> /dev/null; then
        COMPOSE_VERSION=$(docker-compose --version 2>/dev/null || echo "installed")
        log_info "Docker Compose 已安装 (独立版本): $COMPOSE_VERSION"
        log_warn "建议升级到 Docker Compose V2 (插件模式)"
        return 0
    fi

    log_error "Docker Compose 未安装"
    log_error "安装方法: 升级 Docker 到最新版本，或运行: apt-get install docker-compose-plugin"
    exit 1
}

# 下载 Harbor (如果需要)
download_harbor() {
    if [ "$INSTALL_MODE" = "download" ]; then
        log_info "开始下载 Harbor 安装包..."

        mkdir -p "$INSTALL_DIR"
        cd "$INSTALL_DIR"

        # 检查是否已下载
        if [ -f "$HARBOR_PACKAGE" ]; then
            log_warn "安装包已存在: $HARBOR_PACKAGE"
            read -p "是否重新下载? [y/N]: " REDOWNLOAD
            if [[ ! "$REDOWNLOAD" =~ ^[Yy]$ ]]; then
                log_info "使用已存在的安装包"
                return 0
            else
                rm -f "$HARBOR_PACKAGE"
            fi
        fi

        # 使用 wget 下载
        log_info "下载中，请稍候..."
        if wget -O "$HARBOR_PACKAGE" "$DOWNLOAD_URL"; then
            log_info "下载完成"
        else
            log_error "下载失败"
            log_error "请检查网络连接或下载地址是否正确"
            exit 1
        fi

        # 验证下载的文件
        if [ ! -f "$HARBOR_PACKAGE" ]; then
            log_error "下载的文件不存在"
            exit 1
        fi

        # 检查文件大小
        FILE_SIZE=$(stat -c%s "$HARBOR_PACKAGE" 2>/dev/null || stat -f%z "$HARBOR_PACKAGE" 2>/dev/null)
        if [ "$FILE_SIZE" -lt 1000000 ]; then
            log_error "下载的文件大小异常 (< 1MB)，可能下载不完整"
            exit 1
        fi

        log_info "文件验证通过，大小: $(du -h "$HARBOR_PACKAGE" | awk '{print $1}')"
    else
        log_info "使用本地安装包，跳过下载"
    fi
}

# 解压 Harbor
extract_harbor() {
    log_info "解压 Harbor 安装包..."

    mkdir -p "$INSTALL_DIR"
    cd "$INSTALL_DIR"

    # 如果 harbor 目录已存在（可能是清理不彻底），删除它
    if [ -d "$INSTALL_DIR/harbor" ]; then
        log_warn "检测到残留的 harbor 目录，正在清理..."
        rm -rf "$INSTALL_DIR/harbor"
    fi

    # 解压到 /opt/harbor
    tar -zxf "$HARBOR_PACKAGE" -C "$INSTALL_DIR" --strip-components=0

    if [ ! -d "$INSTALL_DIR/harbor" ]; then
        log_error "解压失败，未找到 harbor 目录"
        exit 1
    fi

    log_info "解压完成"
}

# 生成 SSL 证书
generate_ssl_cert() {
    log_info "生成 SSL 证书..."

    CERT_DIR="/opt/harbor/cert"
    mkdir -p "$CERT_DIR"
    cd "$CERT_DIR"

    # 生成 CA 私钥
    openssl genrsa -out ca.key 4096 2>/dev/null

    # 生成 CA 证书
    openssl req -x509 -new -nodes -sha512 -days 3650 \
        -subj "/C=CN/ST=Beijing/L=Beijing/O=Harbor/OU=IT/CN=Harbor-CA" \
        -key ca.key \
        -out ca.crt 2>/dev/null

    # 生成服务器私钥
    openssl genrsa -out server.key 4096 2>/dev/null

    # 生成证书签名请求
    openssl req -sha512 -new \
        -subj "/C=CN/ST=Beijing/L=Beijing/O=Harbor/OU=IT/CN=$HARBOR_HOST" \
        -key server.key \
        -out server.csr 2>/dev/null

    # 创建 x509 v3 扩展文件
    cat > v3.ext <<EOF
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names

[alt_names]
EOF

    # 判断是 IP 还是域名
    if [[ $HARBOR_HOST =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "IP.1=$HARBOR_HOST" >> v3.ext
        echo "DNS.1=localhost" >> v3.ext
    else
        echo "DNS.1=$HARBOR_HOST" >> v3.ext
        echo "DNS.2=localhost" >> v3.ext
    fi

    # 生成服务器证书
    openssl x509 -req -sha512 -days 3650 \
        -extfile v3.ext \
        -CA ca.crt -CAkey ca.key -CAcreateserial \
        -in server.csr \
        -out server.crt 2>/dev/null

    # 设置权限
    chmod 644 server.crt ca.crt
    chmod 600 server.key ca.key

    log_info "SSL 证书生成完成"
}

# 配置 Docker 信任证书
configure_docker_cert() {
    log_info "配置 Docker 证书信任..."

    # Docker 证书目录 - 443 端口时不加端口号
    if [ "$HTTPS_PORT" = "443" ]; then
        DOCKER_CERT_DIR="/etc/docker/certs.d/$HARBOR_HOST"
    else
        DOCKER_CERT_DIR="/etc/docker/certs.d/$HARBOR_HOST:$HTTPS_PORT"
    fi

    mkdir -p "$DOCKER_CERT_DIR"
    cp /opt/harbor/cert/ca.crt "$DOCKER_CERT_DIR/"

    # 系统证书信任 (兼容不同发行版)
    if [ -d "/etc/pki/ca-trust/source/anchors" ]; then
        # RHEL/CentOS
        cp /opt/harbor/cert/ca.crt /etc/pki/ca-trust/source/anchors/harbor-ca.crt
        update-ca-trust 2>/dev/null || true
    elif [ -d "/usr/local/share/ca-certificates" ]; then
        # Ubuntu/Debian
        cp /opt/harbor/cert/ca.crt /usr/local/share/ca-certificates/harbor-ca.crt
        update-ca-certificates 2>/dev/null || true
    fi

    log_info "证书配置完成"
    log_info "证书目录: $DOCKER_CERT_DIR"
}

# 配置 Harbor
configure_harbor() {
    log_info "配置 Harbor..."

    cd /opt/harbor/harbor

    if [ ! -f "harbor.yml.tmpl" ]; then
        log_error "未找到 harbor.yml.tmpl 文件"
        exit 1
    fi

    cp harbor.yml.tmpl harbor.yml

    # 转义所有用户输入的值
    ESCAPED_HARBOR_HOST=$(sed_escape "$HARBOR_HOST")
    ESCAPED_ADMIN_PASSWORD=$(sed_escape "$ADMIN_PASSWORD")
    ESCAPED_DATA_DIR=$(sed_escape "$DATA_DIR")

    # 使用 sed 修改配置
    # 1. 修改 hostname
    sed -i "s|^hostname:.*|hostname: $ESCAPED_HARBOR_HOST|" harbor.yml

    # 2. 配置 HTTP（根据用户选择）
    if [ "$ENABLE_HTTP" = true ]; then
        # 启用 HTTP，修改端口
        log_info "配置 HTTP 端口: $HTTP_PORT"
        sed -i "/^http:/,/^[^ ]/ s|^  port:.*|  port: $HTTP_PORT|" harbor.yml
    else
        # 禁用 HTTP，注释掉整个 http 区块
        log_info "禁用 HTTP"
        sed -i '/^http:/,/^  port:.*/ s|^|# |' harbor.yml
    fi

    # 3. 修改 HTTPS 端口
    sed -i "/^https:/,/^[^ ]/ s|^  port:.*|  port: $HTTPS_PORT|" harbor.yml

    # 4. 修改证书路径
    sed -i "/^https:/,/^[^ ]/ s|^  certificate:.*|  certificate: /opt/harbor/cert/server.crt|" harbor.yml
    sed -i "/^https:/,/^[^ ]/ s|^  private_key:.*|  private_key: /opt/harbor/cert/server.key|" harbor.yml

    # 5. 修改管理员密码
    sed -i "s|^harbor_admin_password:.*|harbor_admin_password: $ESCAPED_ADMIN_PASSWORD|" harbor.yml

    # 6. 修改数据目录
    sed -i "s|^data_volume:.*|data_volume: $ESCAPED_DATA_DIR|" harbor.yml

    # 设置权限
    chmod 600 harbor.yml

    log_info "Harbor 配置完成"
}

# 准备并安装 Harbor
install_harbor() {
    log_info "准备 Harbor 配置..."

    cd /opt/harbor/harbor

    # 执行 prepare 脚本
    ./prepare

    log_info "安装 Harbor..."

    # 执行安装
    ./install.sh

    log_info "Harbor 安装完成"
}

# 网络回环测试
network_loopback_test() {
    log_info "执行网络回环测试..."

    echo ""
    echo "=========================================="
    echo "网络诊断"
    echo "=========================================="

    # 等待服务启动
    log_info "等待 Harbor 服务启动..."
    sleep 15

    # 1. 测试本地回环
    echo ""
    echo "[测试 1] 本地回环测试 (localhost)"
    if curl -k -s --connect-timeout 5 https://localhost:$HTTPS_PORT > /dev/null 2>&1; then
        log_info "✓ localhost 访问正常"
    else
        log_warn "✗ localhost 访问失败"
    fi

    # 2. 测试配置的 hostname
    echo ""
    echo "[测试 2] Hostname 访问测试 ($HARBOR_HOST)"
    if curl -k -s --connect-timeout 5 https://$HARBOR_HOST:$HTTPS_PORT > /dev/null 2>&1; then
        log_info "✓ $HARBOR_HOST 访问正常"
    else
        log_warn "✗ $HARBOR_HOST 访问失败"
        echo ""
        log_warn "可能的原因:"
        log_warn "1. 如果 $HARBOR_HOST 是公网 IP，可能需要配置路由或安全组"
        log_warn "2. 防火墙可能阻止了本地回环访问公网 IP"
        log_warn "3. DNS 解析可能存在问题"
    fi

    # 3. 测试 Docker login
    echo ""
    echo "[测试 3] Docker Login 测试"

    # 尝试 docker login
    echo "$ADMIN_PASSWORD" | docker login $HARBOR_HOST:$HTTPS_PORT -u admin --password-stdin > /dev/null 2>&1

    if [ $? -eq 0 ]; then
        log_info "✓ Docker login 成功"
        docker logout $HARBOR_HOST:$HTTPS_PORT > /dev/null 2>&1
    else
        log_warn "✗ Docker login 失败"
        echo ""
        log_warn "建议检查:"
        log_warn "1. 重启 Docker 服务: systemctl restart docker"
        log_warn "2. 验证证书配置: ls -la $DOCKER_CERT_DIR"
        log_warn "3. 手动测试: docker login $HARBOR_HOST:$HTTPS_PORT"
    fi

    # 4. 检测公网 IP 回环问题
    echo ""
    echo "[测试 4] 公网 IP 回环检测"

    # 检查是否使用了公网 IP
    if [[ $HARBOR_HOST =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        # 获取本机内网 IP
        LOCAL_IP=$(ip addr show | grep 'inet ' | grep -v '127.0.0.1' | head -1 | awk '{print $2}' | cut -d/ -f1)

        if [ "$HARBOR_HOST" != "$LOCAL_IP" ]; then
            log_warn "检测到 Harbor 使用公网 IP: $HARBOR_HOST"
            log_warn "本机内网 IP: $LOCAL_IP"
            echo ""
            log_warn "公网 IP 回环访问可能存在问题，建议:"
            log_warn "1. 在 /etc/hosts 添加映射: echo '$LOCAL_IP $HARBOR_HOST' >> /etc/hosts"
            log_warn "2. 或使用内网 IP 重新配置 Harbor"
            log_warn "3. 或配置 NAT 回环 (需要网络设备支持)"

            # 提供修复建议
            echo ""
            read -p "是否自动添加 hosts 映射? [y/N]: " FIX_HOSTS
            if [[ "$FIX_HOSTS" =~ ^[Yy]$ ]]; then
                # 检查是否已存在
                if ! grep -q "$HARBOR_HOST" /etc/hosts; then
                    echo "$LOCAL_IP $HARBOR_HOST" >> /etc/hosts
                    log_info "已添加 hosts 映射，重新测试连接..."

                    sleep 2
                    if curl -k -s --connect-timeout 5 https://$HARBOR_HOST:$HTTPS_PORT > /dev/null 2>&1; then
                        log_info "✓ 修复后访问正常"
                    else
                        log_warn "✗ 修复后仍无法访问，可能需要其他配置"
                    fi
                else
                    log_info "hosts 映射已存在"
                fi
            fi
        else
            log_info "✓ 使用内网 IP，无回环问题"
        fi
    else
        log_info "使用域名: $HARBOR_HOST"

        # 测试域名解析
        if host "$HARBOR_HOST" > /dev/null 2>&1; then
            RESOLVED_IP=$(host "$HARBOR_HOST" | grep "has address" | awk '{print $4}' | head -1)
            log_info "域名解析: $HARBOR_HOST -> $RESOLVED_IP"
        else
            log_warn "域名无法解析，可能需要配置 DNS 或 /etc/hosts"
        fi
    fi

    # 5. 端口监听检查
    echo ""
    echo "[测试 5] 端口监听检查"
    if netstat -tuln 2>/dev/null | grep -q ":$HTTPS_PORT " || ss -tuln 2>/dev/null | grep -q ":$HTTPS_PORT "; then
        log_info "✓ 端口 $HTTPS_PORT 正常监听"
    else
        log_warn "✗ 端口 $HTTPS_PORT 未监听"
    fi

    # 6. 防火墙检查
    echo ""
    echo "[测试 6] 防火墙检查"
    if systemctl is-active --quiet firewalld; then
        if firewall-cmd --list-ports 2>/dev/null | grep -q "$HTTPS_PORT/tcp"; then
            log_info "✓ 防火墙已开放端口 $HTTPS_PORT"
        else
            log_warn "✗ 防火墙未开放端口 $HTTPS_PORT"
            read -p "是否开放防火墙端口? [y/N]: " OPEN_FW
            if [[ "$OPEN_FW" =~ ^[Yy]$ ]]; then
                firewall-cmd --permanent --add-port=$HTTPS_PORT/tcp
                firewall-cmd --reload
                log_info "已开放防火墙端口"
            fi
        fi
    else
        log_info "防火墙未运行"
    fi

    echo ""
    echo "=========================================="
    echo "网络诊断完成"
    echo "=========================================="
    echo ""
}

# 显示安装信息
show_info() {
    echo ""
    echo "=========================================="
    echo "Harbor 安装完成"
    echo "=========================================="
    echo ""

    # 访问地址
    if [ "$ENABLE_HTTP" = true ]; then
        echo "HTTP 访问: http://$HARBOR_HOST:$HTTP_PORT"
        echo "HTTPS 访问: https://$HARBOR_HOST:$HTTPS_PORT (推荐)"
    else
        echo "访问地址: https://$HARBOR_HOST:$HTTPS_PORT"
        echo "HTTP: 已禁用"
    fi

    echo ""
    echo "用户名: admin"
    echo "密码: $ADMIN_PASSWORD"
    echo ""
    echo "证书位置: /opt/harbor/cert/"
    echo "配置文件: /opt/harbor/harbor/harbor.yml"
    echo "数据目录: $DATA_DIR"
    echo ""
    echo "常用命令:"
    echo "  启动: cd /opt/harbor/harbor && docker compose start"
    echo "  停止: cd /opt/harbor/harbor && docker compose stop"
    echo "  重启: cd /opt/harbor/harbor && docker compose restart"
    echo "  查看日志: cd /opt/harbor/harbor && docker compose logs -f"
    echo "  查看状态: cd /opt/harbor/harbor && docker compose ps"
    echo "  卸载: ./harbor_install.sh --uninstall"
    echo ""
    echo "开发机配置:"
    echo "  1. 下载证书: scp root@$HARBOR_HOST:/opt/harbor/cert/ca.crt ."

    if [ "$HTTPS_PORT" = "443" ]; then
        echo "  2. 配置 Docker: 将 ca.crt 放到 /etc/docker/certs.d/$HARBOR_HOST/"
        echo "  3. 登录: docker login $HARBOR_HOST"
    else
        echo "  2. 配置 Docker: 将 ca.crt 放到 /etc/docker/certs.d/$HARBOR_HOST:$HTTPS_PORT/"
        echo "  3. 登录: docker login $HARBOR_HOST:$HTTPS_PORT"
    fi

    echo ""
    echo "=========================================="
    echo ""
}

# 主函数
main() {
    # 检查是否为卸载模式
    if [ "$1" = "--uninstall" ]; then
        echo ""
        echo "=========================================="
        echo "Harbor 卸载工具"
        echo "=========================================="
        echo ""

        check_root

        if [ ! -d "/opt/harbor/harbor" ] && ! docker compose -f /opt/harbor/harbor/docker-compose.yml ps 2>/dev/null | grep -q "Up" 2>/dev/null; then
            log_warn "未检测到 Harbor 安装"
            exit 0
        fi

        log_warn "即将卸载 Harbor"
        read -p "确认卸载? [y/N]: " CONFIRM_UNINSTALL
        if [[ ! "$CONFIRM_UNINSTALL" =~ ^[Yy]$ ]]; then
            log_info "卸载已取消"
            exit 0
        fi

        cleanup_old_installation
        log_info "Harbor 卸载完成"
        exit 0
    fi

    # 正常安装流程
    echo ""
    echo "=========================================="
    echo "Harbor 自动安装脚本"
    echo "=========================================="
    echo ""

    check_root
    check_args "$@"
    check_existing_installation
    get_config

    log_info "开始安装..."

    check_docker
    check_docker_compose
    download_harbor
    extract_harbor
    generate_ssl_cert
    configure_docker_cert
    configure_harbor
    install_harbor
    network_loopback_test
    show_info

    log_info "安装完成"
}

# 执行主函数
main "$@"
