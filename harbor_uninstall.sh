#!/bin/bash

################################################################################
# Harbor 完全卸载脚本
# 适用于: BigCloud Enterprise Linux / CentOS / RHEL / Ubuntu
# 版本: 2.0
# 作者: 5372604@qq.com
# 日期: 2025-11-07
#
# 功能说明:
# 1. 停止并删除所有 Harbor 容器、卷、网络
# 2. 清理 Harbor Docker 镜像（可选）
# 3. 删除证书配置（Docker 和系统）
# 4. 删除安装文件和配置
# 5. 清理数据目录（可选，二次确认）
# 6. 清理防火墙规则（可选）
#
# 使用方法:
#   ./harbor_uninstall.sh              # 交互式卸载
#   ./harbor_uninstall.sh --force      # 强制卸载（保留数据）
#   ./harbor_uninstall.sh --purge      # 完全卸载（删除所有数据，需确认）
################################################################################

set -e  # 遇到错误立即退出

# 日志函数 (简化版，与安装脚本一致)
log_info() {
    echo "[INFO] $1"
}

log_warn() {
    echo "[WARN] $1"
}

log_error() {
    echo "[ERROR] $1"
}

# 检查是否为 root 用户
check_root() {
    if [ "$EUID" -ne 0 ]; then
        log_error "请使用 root 用户运行此脚本"
        exit 1
    fi
}

# 读取 Harbor 配置信息
read_harbor_config() {
    log_info "读取 Harbor 配置..."

    # 检查 Harbor 是否存在
    if [ ! -d "/opt/harbor/harbor" ] && [ ! -f "/opt/harbor/harbor/harbor.yml" ]; then
        log_warn "未检测到 Harbor 安装"

        # 仍然尝试清理残留
        read -p "是否尝试清理可能的残留文件? [y/N]: " CLEANUP_RESIDUAL
        if [[ ! "$CLEANUP_RESIDUAL" =~ ^[Yy]$ ]]; then
            log_info "卸载已取消"
            exit 0
        fi

        HARBOR_EXISTS=false
        DATA_DIR="/data"
        HARBOR_HOST="unknown"
        HTTP_PORT=""
        HTTPS_PORT=""
    else
        HARBOR_EXISTS=true

        # 读取配置
        if [ -f "/opt/harbor/harbor/harbor.yml" ]; then
            DATA_DIR=$(grep "^data_volume:" /opt/harbor/harbor/harbor.yml 2>/dev/null | awk '{print $2}' || echo "/data")
            HARBOR_HOST=$(grep "^hostname:" /opt/harbor/harbor/harbor.yml 2>/dev/null | awk '{print $2}' || echo "unknown")

            # 读取 HTTP 端口（可能被注释）
            HTTP_PORT=$(grep -E "^  port:" /opt/harbor/harbor/harbor.yml 2>/dev/null | head -1 | awk '{print $2}' || echo "")

            # 读取 HTTPS 端口
            HTTPS_PORT=$(grep -E "^  port:" /opt/harbor/harbor/harbor.yml 2>/dev/null | tail -1 | awk '{print $2}' || echo "443")
        else
            DATA_DIR="/data"
            HARBOR_HOST="unknown"
            HTTP_PORT=""
            HTTPS_PORT="443"
        fi

        log_info "Harbor 主机: $HARBOR_HOST"
        log_info "HTTPS 端口: $HTTPS_PORT"
        [ -n "$HTTP_PORT" ] && log_info "HTTP 端口: $HTTP_PORT"
        log_info "数据目录: $DATA_DIR"
    fi
}

# 确认卸载
confirm_uninstall() {
    echo ""
    echo "=========================================="
    echo "Harbor 卸载确认"
    echo "=========================================="
    echo ""

    # 根据运行模式显示不同的确认信息
    if [ "$FORCE_MODE" = true ]; then
        log_warn "强制卸载模式：将删除 Harbor 但保留数据目录"
    elif [ "$PURGE_MODE" = true ]; then
        log_error "完全卸载模式：将删除 Harbor 及所有数据"
    else
        log_warn "交互式卸载模式"
    fi

    echo ""
    echo "将要执行的操作："
    echo "  ✓ 停止并删除所有 Harbor 容器"
    echo "  ✓ 删除 Harbor Docker 卷"
    echo "  ✓ 删除 Harbor Docker 网络"
    echo "  ✓ 清理证书配置（Docker 和系统）"
    echo "  ✓ 删除 Harbor 安装文件 (/opt/harbor)"

    if [ "$PURGE_MODE" = true ]; then
        echo "  ✓ 删除数据目录 ($DATA_DIR) - 完全卸载模式"
    else
        echo "  ? 询问是否删除数据目录 ($DATA_DIR)"
    fi

    echo "  ? 询问是否删除 Docker 镜像"
    echo "  ? 询问是否清理防火墙规则"
    echo ""
    echo "=========================================="
    echo ""

    if [ "$FORCE_MODE" != true ] && [ "$PURGE_MODE" != true ]; then
        read -p "确认卸载 Harbor? [y/N]: " CONFIRM
        if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
            log_info "卸载已取消"
            exit 0
        fi
    fi
}

# 停止 Harbor 服务
stop_harbor() {
    log_info "停止 Harbor 服务..."

    # 使用 docker compose 停止
    if [ -f "/opt/harbor/harbor/docker-compose.yml" ]; then
        cd /opt/harbor/harbor

        log_info "停止所有容器..."
        docker compose down -v 2>/dev/null || log_warn "docker compose down 失败，继续..."

        # 等待容器完全停止
        sleep 2

        log_info "Harbor 容器已停止"
    else
        log_warn "未找到 docker-compose.yml，跳过"
    fi
}

# 删除 Docker 容器
remove_containers() {
    log_info "删除 Harbor 容器..."

    # 查找所有 Harbor 相关容器（包括已停止的）
    CONTAINERS=$(docker ps -a --filter "name=harbor" --format "{{.Names}}" 2>/dev/null || true)
    CONTAINERS="$CONTAINERS $(docker ps -a --filter "name=nginx" --filter "ancestor=goharbor/nginx-photon" --format "{{.Names}}" 2>/dev/null || true)"
    CONTAINERS="$CONTAINERS $(docker ps -a --filter "name=redis" --filter "ancestor=goharbor/redis-photon" --format "{{.Names}}" 2>/dev/null || true)"
    CONTAINERS="$CONTAINERS $(docker ps -a --filter "name=registry" --filter "ancestor=goharbor/registry-photon" --format "{{.Names}}" 2>/dev/null || true)"

    # 去重
    CONTAINERS=$(echo "$CONTAINERS" | tr ' ' '\n' | sort -u | grep -v "^$" || true)

    if [ -n "$CONTAINERS" ]; then
        log_info "找到以下容器:"
        echo "$CONTAINERS" | sed 's/^/  - /'

        echo "$CONTAINERS" | xargs -r docker rm -f 2>/dev/null || true
        log_info "容器已删除"
    else
        log_info "未找到 Harbor 容器"
    fi
}

# 删除 Docker 卷
remove_volumes() {
    log_info "删除 Harbor Docker 卷..."

    # 查找 Harbor 相关卷
    VOLUMES=$(docker volume ls --filter "name=harbor" --format "{{.Name}}" 2>/dev/null || true)

    if [ -n "$VOLUMES" ]; then
        log_info "找到以下卷:"
        echo "$VOLUMES" | sed 's/^/  - /'

        echo "$VOLUMES" | xargs -r docker volume rm -f 2>/dev/null || log_warn "部分卷删除失败，可能仍在使用"
        log_info "卷已删除"
    else
        log_info "未找到 Harbor 卷"
    fi
}

# 删除 Docker 镜像
remove_images() {
    log_info "Harbor Docker 镜像清理..."

    # 查找 Harbor 相关镜像
    IMAGES=$(docker images --filter "reference=goharbor/*" --format "{{.Repository}}:{{.Tag}}" 2>/dev/null || true)

    if [ -n "$IMAGES" ]; then
        echo ""
        log_info "找到以下 Harbor 镜像:"
        echo "$IMAGES" | sed 's/^/  - /'

        IMAGE_SIZE=$(docker images --filter "reference=goharbor/*" --format "{{.Size}}" 2>/dev/null | head -1)
        log_info "删除镜像可释放约: $(docker images --filter "reference=goharbor/*" | tail -n +2 | wc -l) 个镜像"

        echo ""
        if [ "$FORCE_MODE" = true ] || [ "$PURGE_MODE" = true ]; then
            DELETE_IMAGES="y"
        else
            read -p "是否删除 Harbor Docker 镜像? [y/N]: " DELETE_IMAGES
        fi

        if [[ "$DELETE_IMAGES" =~ ^[Yy]$ ]]; then
            echo "$IMAGES" | xargs -r docker rmi -f 2>/dev/null || log_warn "部分镜像删除失败"
            log_info "镜像已删除"
        else
            log_info "保留 Harbor 镜像"
        fi
    else
        log_info "未找到 Harbor 镜像"
    fi
}

# 删除 Docker 网络
remove_networks() {
    log_info "删除 Harbor Docker 网络..."

    # 查找 Harbor 相关网络
    NETWORKS=$(docker network ls --filter "name=harbor" --format "{{.Name}}" 2>/dev/null || true)

    if [ -n "$NETWORKS" ]; then
        log_info "找到以下网络:"
        echo "$NETWORKS" | sed 's/^/  - /'

        for network in $NETWORKS; do
            docker network rm "$network" 2>/dev/null || log_warn "网络 $network 删除失败（可能仍在使用）"
        done
        log_info "网络已删除"
    else
        log_info "未找到 Harbor 网络"
    fi
}

# 删除证书配置
remove_certificates() {
    log_info "删除证书配置..."

    # 删除 Docker 证书目录（支持多种端口组合）
    if [ -n "$HARBOR_HOST" ] && [ "$HARBOR_HOST" != "unknown" ]; then
        # 尝试删除可能的证书目录
        CERT_DIRS=(
            "/etc/docker/certs.d/$HARBOR_HOST"
            "/etc/docker/certs.d/$HARBOR_HOST:443"
            "/etc/docker/certs.d/$HARBOR_HOST:$HTTPS_PORT"
        )

        for cert_dir in "${CERT_DIRS[@]}"; do
            if [ -d "$cert_dir" ]; then
                rm -rf "$cert_dir"
                log_info "已删除 Docker 证书目录: $cert_dir"
            fi
        done
    fi

    # 删除系统证书 (RHEL/CentOS)
    if [ -f "/etc/pki/ca-trust/source/anchors/harbor-ca.crt" ]; then
        rm -f /etc/pki/ca-trust/source/anchors/harbor-ca.crt
        update-ca-trust 2>/dev/null || true
        log_info "已删除系统证书 (RHEL/CentOS)"
    fi

    # 删除系统证书 (Ubuntu/Debian)
    if [ -f "/usr/local/share/ca-certificates/harbor-ca.crt" ]; then
        rm -f /usr/local/share/ca-certificates/harbor-ca.crt
        update-ca-certificates 2>/dev/null || true
        log_info "已删除系统证书 (Ubuntu/Debian)"
    fi

    # 删除证书文件目录
    if [ -d "/opt/harbor/cert" ]; then
        rm -rf /opt/harbor/cert
        log_info "已删除证书文件: /opt/harbor/cert"
    fi

    log_info "证书配置已清理"
}

# 删除防火墙规则
remove_firewall_rules() {
    log_info "防火墙规则清理..."

    if systemctl is-active --quiet firewalld 2>/dev/null; then
        echo ""

        if [ "$FORCE_MODE" = true ] || [ "$PURGE_MODE" = true ]; then
            DELETE_FIREWALL="n"
        else
            # 显示当前防火墙规则
            log_info "当前开放的端口:"
            firewall-cmd --list-ports 2>/dev/null | grep -E "(80|443|808[0-9]|844[0-9])" || log_info "  未找到 Harbor 相关端口"

            echo ""
            read -p "是否删除 Harbor 防火墙规则? [y/N]: " DELETE_FIREWALL
        fi

        if [[ "$DELETE_FIREWALL" =~ ^[Yy]$ ]]; then
            # 删除常见的 Harbor 端口
            PORTS_TO_REMOVE=(80 443 8080 8081 8082 8443 8444)

            for port in "${PORTS_TO_REMOVE[@]}"; do
                firewall-cmd --permanent --remove-port=${port}/tcp 2>/dev/null && log_info "已删除端口: $port" || true
            done

            # 如果读取到了自定义端口，也删除
            [ -n "$HTTP_PORT" ] && firewall-cmd --permanent --remove-port=${HTTP_PORT}/tcp 2>/dev/null && log_info "已删除自定义 HTTP 端口: $HTTP_PORT" || true
            [ -n "$HTTPS_PORT" ] && [ "$HTTPS_PORT" != "443" ] && firewall-cmd --permanent --remove-port=${HTTPS_PORT}/tcp 2>/dev/null && log_info "已删除自定义 HTTPS 端口: $HTTPS_PORT" || true

            firewall-cmd --reload 2>/dev/null || true
            log_info "防火墙规则已更新"
        else
            log_info "保留防火墙规则"
        fi
    else
        log_info "firewalld 未运行，跳过"
    fi
}

# 删除 Harbor 安装文件
remove_installation_files() {
    log_info "删除 Harbor 安装文件..."

    if [ -d "/opt/harbor" ]; then
        # 列出将要删除的内容
        log_info "将删除以下目录:"
        [ -d "/opt/harbor/harbor" ] && echo "  - /opt/harbor/harbor (程序文件)"
        [ -d "/opt/harbor/cert" ] && echo "  - /opt/harbor/cert (证书)"

        # 列出其他文件
        OTHER_FILES=$(find /opt/harbor -maxdepth 1 -type f 2>/dev/null || true)
        if [ -n "$OTHER_FILES" ]; then
            echo "  - 其他文件: $(echo "$OTHER_FILES" | wc -l) 个"
        fi

        # 删除整个安装目录
        rm -rf /opt/harbor
        log_info "Harbor 安装文件已删除: /opt/harbor"
    else
        log_info "Harbor 安装目录不存在"
    fi
}

# 删除数据目录
remove_data_directory() {
    log_info "数据目录处理..."

    echo ""
    echo "=========================================="
    echo "数据目录清理"
    echo "=========================================="
    echo ""

    if [ ! -d "$DATA_DIR" ]; then
        log_info "数据目录不存在: $DATA_DIR"
        return
    fi

    # 显示数据目录信息
    DATA_SIZE=$(du -sh "$DATA_DIR" 2>/dev/null | awk '{print $1}' || echo "未知")
    log_warn "数据目录: $DATA_DIR"
    log_warn "目录大小: $DATA_SIZE"

    echo ""
    log_error "警告：删除数据目录将永久删除以下内容："
    echo "  - 所有镜像仓库数据"
    echo "  - 项目配置"
    echo "  - 用户数据"
    echo "  - 日志文件"
    echo "  - 数据库数据"
    echo ""
    log_error "此操作不可恢复！"
    echo ""

    # 根据模式决定是否删除
    if [ "$PURGE_MODE" = true ]; then
        # 完全卸载模式，仍需要确认
        read -p "完全卸载模式: 是否删除数据目录? 输入 'YES' 确认: " CONFIRM_DELETE

        if [ "$CONFIRM_DELETE" = "YES" ]; then
            log_info "正在删除数据目录..."
            rm -rf "$DATA_DIR"
            log_info "数据目录已删除: $DATA_DIR"
        else
            log_info "保留数据目录"
        fi
    else
        # 交互式或强制模式
        read -p "是否删除数据目录 $DATA_DIR? [y/N]: " DELETE_DATA

        if [[ "$DELETE_DATA" =~ ^[Yy]$ ]]; then
            echo ""
            read -p "再次确认删除？输入 'YES' 确认: " FINAL_CONFIRM

            if [ "$FINAL_CONFIRM" = "YES" ]; then
                log_info "正在删除数据目录..."
                rm -rf "$DATA_DIR"
                log_info "数据目录已删除: $DATA_DIR"
            else
                log_info "取消删除数据目录"
            fi
        else
            log_info "保留数据目录: $DATA_DIR"
            log_info "如需手动删除: rm -rf $DATA_DIR"
        fi
    fi

    echo ""
    echo "=========================================="
    echo ""
}

# 清理 Docker 资源（可选）
cleanup_docker() {
    log_info "Docker 资源清理（可选）..."

    echo ""
    if [ "$FORCE_MODE" = true ] || [ "$PURGE_MODE" = true ]; then
        CLEANUP="n"
    else
        read -p "是否执行 Docker 系统清理？(清理所有未使用的容器、网络、镜像等) [y/N]: " CLEANUP
    fi

    if [[ "$CLEANUP" =~ ^[Yy]$ ]]; then
        log_info "执行 Docker 系统清理..."
        docker system prune -af --volumes
        log_info "Docker 清理完成"
    else
        log_info "跳过 Docker 系统清理"
    fi
}

# 显示卸载结果
show_result() {
    echo ""
    echo "=========================================="
    echo "Harbor 卸载完成"
    echo "=========================================="
    echo ""
    log_info "已完成以下操作:"
    echo "  ✓ 停止并删除 Harbor 容器"
    echo "  ✓ 删除 Harbor Docker 卷"
    echo "  ✓ 删除 Harbor Docker 网络"
    echo "  ✓ 清理证书配置"
    echo "  ✓ 删除安装文件"
    echo ""

    # 检查残留
    RESIDUAL_FOUND=false

    if [ -d "$DATA_DIR" ]; then
        RESIDUAL_FOUND=true
        log_warn "保留的资源:"
        echo "  - 数据目录: $DATA_DIR"
        echo "    手动删除: rm -rf $DATA_DIR"
    fi

    # 检查是否还有 Harbor 容器
    REMAINING_CONTAINERS=$(docker ps -a --filter "name=harbor" --format "{{.Names}}" 2>/dev/null || true)
    if [ -n "$REMAINING_CONTAINERS" ]; then
        RESIDUAL_FOUND=true
        log_warn "  - 残留容器: $(echo "$REMAINING_CONTAINERS" | wc -l) 个"
        echo "    手动删除: docker rm -f $REMAINING_CONTAINERS"
    fi

    # 检查是否还有 Harbor 镜像
    REMAINING_IMAGES=$(docker images --filter "reference=goharbor/*" -q 2>/dev/null | wc -l || echo "0")
    if [ "$REMAINING_IMAGES" -gt 0 ]; then
        RESIDUAL_FOUND=true
        log_warn "  - 残留镜像: $REMAINING_IMAGES 个"
        echo "    手动删除: docker rmi -f \$(docker images goharbor/* -q)"
    fi

    if [ "$RESIDUAL_FOUND" = false ]; then
        echo ""
        log_info "所有 Harbor 资源已完全清理！"
    fi

    echo ""
    log_info "如需重新安装 Harbor，请运行: ./harbor_install.sh"
    echo ""
    echo "=========================================="
    echo ""
}

# 主函数
main() {
    echo ""
    echo "=========================================="
    echo "Harbor 完全卸载脚本"
    echo "=========================================="
    echo ""

    # 解析参数
    FORCE_MODE=false
    PURGE_MODE=false

    if [ "$1" = "--force" ]; then
        FORCE_MODE=true
        log_info "运行模式: 强制卸载（保留数据）"
    elif [ "$1" = "--purge" ]; then
        PURGE_MODE=true
        log_warn "运行模式: 完全卸载（删除所有数据）"
    else
        log_info "运行模式: 交互式卸载"
    fi

    echo ""

    check_root
    read_harbor_config
    confirm_uninstall

    log_info "开始卸载 Harbor..."
    echo ""

    stop_harbor
    remove_containers
    remove_volumes
    remove_networks
    remove_images
    remove_certificates
    remove_firewall_rules
    remove_installation_files
    remove_data_directory
    cleanup_docker

    show_result

    log_info "卸载流程完成！"
}

# 执行主函数
main "$@"
