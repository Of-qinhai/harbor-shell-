# Harbor 自动化安装/卸载脚本

一套专业的 Harbor 镜像仓库自动化部署和卸载脚本，支持离线安装、在线下载、智能端口检测、完整清理等功能。

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Shell Script](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Harbor](https://img.shields.io/badge/Harbor-v2.14.0-blue.svg)](https://goharbor.io/)


![示例图片](./1.png)
![示例图片](./2.png)
![示例图片](./3.png)
![示例图片](./4.png)
![示例图片](./5.png)
![示例图片](./6.png)

##  功能特性

### 安装脚本 (harbor_install.sh)

- **多种安装方式**
  - 离线安装（本地安装包）
  - 在线下载（自动 wget 下载）
  - 交互式配置

- **智能端口管理**
  - 自动检测端口占用
  - 支持自定义 HTTP/HTTPS 端口
  - HTTP 可选禁用（生产推荐）
  - 端口冲突自动提示并推荐可用端口

- **自动证书配置**
  - 自动生成自签名 SSL 证书（10年有效期）
  - 自动配置 Docker 证书信任
  - 支持 IP 和域名
  - 兼容 RHEL/CentOS 和 Ubuntu/Debian

- **覆盖安装支持**
  - 自动检测已有安装
  - 智能清理旧版本
  - 数据保留/清除可选
  - 支持版本升级

- **网络诊断**
  - 本地回环测试
  - Docker login 测试
  - 公网 IP 回环检测
  - 自动修复建议

- **安全加固**
  - 密码特殊字符安全处理
  - 配置文件权限控制
  - 相对路径自动转换

### 卸载脚本 (harbor_uninstall.sh)

- **完整清理**
  - Docker 容器、卷、网络
  - Harbor 镜像（可选）
  - 证书配置（Docker 和系统）
  - 防火墙规则（可选）
  - 安装文件
  - 数据目录（可选，二次确认）

- **三种运行模式**
  - 交互式卸载（默认）
  - 强制卸载（保留数据）
  - 完全卸载（删除所有数据）

- **智能残留检查**
  - 自动检测残留资源
  - 提供手动清理命令

---

## 前置要求

- **操作系统**: RHEL/CentOS 7+, Ubuntu 18.04+, BigCloud Enterprise Linux
- **权限**: root 用户或 sudo 权限
- **依赖软件**:
  - Docker (推荐 20.10+)
  - Docker Compose (V2 推荐)
- **网络**:
  - 离线安装：无需网络
  - 在线下载：需要访问 GitHub 或自定义下载源
- **磁盘空间**: 建议至少 10GB 可用空间

---

##  快速开始

### 方式一：离线安装（推荐）

```bash
# 1. 下载 Harbor 离线安装包到服务器
wget https://github.com/goharbor/harbor/releases/download/v2.14.0/harbor-offline-installer-v2.14.0.tgz

# 2. 运行安装脚本
chmod +x harbor_install.sh
./harbor_install.sh harbor-offline-installer-v2.14.0.tgz

# 3. 按提示配置并完成安装
```

### 方式二：在线下载安装

```bash
# 1. 运行安装脚本
chmod +x harbor_install.sh
./harbor_install.sh

# 2. 选择 "2. 在线下载"
# 3. 粘贴下载地址，如：
#    https://github.com/goharbor/harbor/releases/download/v2.14.0/harbor-offline-installer-v2.14.0.tgz

# 4. 按提示配置并完成安装
```

### 快速卸载

```bash
# 交互式卸载（推荐）
chmod +x harbor_uninstall.sh
./harbor_uninstall.sh

# 强制卸载（保留数据）
./harbor_uninstall.sh --force

# 完全卸载（删除所有数据）
./harbor_uninstall.sh --purge
```

---

##  详细使用说明

### harbor_install.sh - 安装脚本

#### 使用方法

```bash
# 方式1: 命令行参数 + 本地文件
./harbor_install.sh /path/to/harbor-offline-installer-vX.X.X.tgz

# 方式2: 交互式模式（选择本地文件或在线下载）
./harbor_install.sh
```

#### 配置选项

| 配置项 | 说明 | 默认值 | 备注 |
|--------|------|--------|------|
| Harbor 访问地址 | IP或域名 | 服务器 IP | 支持公网/内网 IP、域名 |
| HTTPS 端口 | HTTPS 访问端口 | 443 | 自动检测占用 |
| HTTP 端口 | HTTP 访问端口 | 80 | 可选，可禁用 |
| 管理员密码 | admin 用户密码 | Harbor12345 | 支持特殊字符 |
| 数据目录 | 数据存储位置 | /data | 建议独立磁盘 |

#### 端口配置说明

**场景 1: 80/443 端口空闲（推荐）**
```
HTTPS 端口: 443
HTTP: 启用，使用 80 端口
```

**场景 2: 80 端口被占用（常见）**
```
[WARN] 检测到 80 端口已被占用（可能是 nginx 或其他 Web 服务）

HTTP 端口选项：
  1. 使用其他端口（如 8080，推荐）  ← 推荐
  2. 禁用 HTTP（仅使用 HTTPS）

请选择 [1/2，默认: 1]: 1
HTTP 端口 [推荐: 8080]: 8080
```

**重要说明:**
- 修改端口**不会影响** Harbor 内部服务通信
- Harbor 使用 Docker 网络，内部服务端口固定
- 外部端口仅用于宿主机映射

#### 网络诊断测试

安装完成后自动执行 6 项测试：

1. **本地回环测试** - 测试 localhost 访问
2. **Hostname 访问测试** - 测试配置的域名/IP
3. **Docker Login 测试** - 自动测试 docker login
4. **公网 IP 回环检测** - 检测公网 IP 访问问题，自动提供修复建议
5. **端口监听检查** - 验证端口正常监听
6. **防火墙检查** - 检查并可选开放端口

#### 覆盖安装

```bash
# 第二次运行安装脚本时
./harbor_install.sh harbor-offline-installer-v2.15.0.tgz

# 输出:
[WARN] 检测到已存在的 Harbor 安装: /opt/harbor/harbor
[WARN] 检测到运行中的 Harbor 容器

========================================
检测到已有 Harbor 安装
========================================

覆盖安装将会：
  1. 停止并删除所有 Harbor 容器
  2. 删除旧的配置文件和证书
  3. 清理安装目录 /opt/harbor/harbor
  4. 可选：清理或保留数据目录

是否继续覆盖安装? [y/N]: y

数据目录处理选项：
  1. 保留数据目录（升级场景，保留镜像和数据库）  ← 推荐
  2. 清空数据目录（全新安装，删除所有数据）

请选择 [1/2，默认: 1]: 1
```

---

### harbor_uninstall.sh - 卸载脚本

#### 使用方法

```bash
# 交互式卸载（默认，推荐）
./harbor_uninstall.sh

# 强制卸载（保留数据，适合升级场景）
./harbor_uninstall.sh --force

# 完全卸载（删除所有数据，需要确认）
./harbor_uninstall.sh --purge
```

#### 清理项目

| 清理项 | 交互式 | --force | --purge | 说明 |
|--------|--------|---------|---------|------|
| Harbor 容器 | ✓ | ✓ | ✓ | 停止并删除所有容器 |
| Docker 卷 | ✓ | ✓ | ✓ | 删除 harbor_* 卷 |
| Docker 网络 | ✓ | ✓ | ✓ | 删除 harbor_* 网络 |
| Docker 镜像 | 询问 | 自动删除 | 自动删除 | goharbor/* 镜像 |
| 证书配置 | ✓ | ✓ | ✓ | Docker 和系统证书 |
| 防火墙规则 | 询问 | 保留 | 保留 | Harbor 相关端口 |
| 安装文件 | ✓ | ✓ | ✓ | /opt/harbor |
| 数据目录 | 询问 | 保留 | 询问后删除 | 镜像、数据库等 |
| Docker 清理 | 询问 | 跳过 | 跳过 | system prune |

#### 卸载示例

**场景 1: 升级 Harbor（保留数据）**

```bash
# 使用强制模式，保留数据
./harbor_uninstall.sh --force

[INFO] 运行模式: 强制卸载（保留数据）
[INFO] 开始卸载 Harbor...

# ... 自动清理容器、镜像、证书等 ...

[INFO] 保留数据目录: /data
[INFO] 卸载流程完成！

# 然后重新安装新版本
./harbor_install.sh harbor-offline-installer-v2.15.0.tgz
```

**场景 2: 完全卸载**

```bash
./harbor_uninstall.sh --purge

[WARN] 运行模式: 完全卸载（删除所有数据）

# ... 清理过程 ...

========================================
数据目录清理
========================================

[WARN] 数据目录: /data
[WARN] 目录大小: 25G

[ERROR] 警告：删除数据目录将永久删除以下内容：
  - 所有镜像仓库数据
  - 项目配置
  - 用户数据
  - 日志文件
  - 数据库数据

[ERROR] 此操作不可恢复！

完全卸载模式: 是否删除数据目录? 输入 'YES' 确认: YES
[INFO] 正在删除数据目录...
[INFO] 数据目录已删除: /data

[INFO] 所有 Harbor 资源已完全清理！
```

---

##  Harbor 架构说明

### 端口映射原理

```
外部请求 → nginx容器(端口映射) → 内部服务(Docker网络)
                                  ├─ harbor-core:8080
                                  ├─ harbor-portal:8080
                                  ├─ registry:5000
                                  └─ ...
```

**关键点:**
- `harbor.yml` 中的 `http.port` 和 `https.port` 是**宿主机映射端口**
- Harbor 内部服务使用 Docker 网络通信，端口固定，不受外部端口影响
- 修改外部端口（如 80→8080）**不会影响** Harbor 内部服务

**实际效果:**

```yaml
# harbor.yml
http:
  port: 8080    # 宿主机端口

# Docker 容器
nginx: 0.0.0.0:8080->8080/tcp  # 外部访问: http://host:8080
harbor-core: 8080/tcp           # 内部通信: http://harbor-core:8080
```

---

## 🖥️ 客户端配置和使用指南

在其他机器（开发机、CI/CD 服务器等）上使用 Harbor 需要配置证书信任。

### 步骤 1: 获取 CA 证书

在 **Harbor 服务器**上执行：

```bash
# 查看证书内容
cat /opt/harbor/cert/ca.crt

# 或者通过 scp 下载到本地
# 在开发机上执行:
scp root@192.168.1.100:/opt/harbor/cert/ca.crt ~/harbor-ca.crt
```

### 步骤 2: 配置证书信任（根据操作系统）

#### Linux 开发机

```bash
# 1. 确定 Harbor 地址和端口
HARBOR_HOST="192.168.1.100"      # Harbor 服务器地址
HARBOR_PORT="443"                 # HTTPS 端口（如果是 443 可以省略端口号）

# 2. 创建 Docker 证书目录
# 注意：如果端口是 443，目录名不带端口号
# 如果端口不是 443（如 8443），目录名要带端口号
if [ "$HARBOR_PORT" = "443" ]; then
    sudo mkdir -p /etc/docker/certs.d/$HARBOR_HOST
    sudo cp ~/harbor-ca.crt /etc/docker/certs.d/$HARBOR_HOST/ca.crt
else
    sudo mkdir -p /etc/docker/certs.d/$HARBOR_HOST:$HARBOR_PORT
    sudo cp ~/harbor-ca.crt /etc/docker/certs.d/$HARBOR_HOST:$HARBOR_PORT/ca.crt
fi

# 3. 重启 Docker（可选，推荐）
sudo systemctl restart docker

# 4. 验证证书配置
ls -la /etc/docker/certs.d/$HARBOR_HOST*/
```

#### macOS 开发机

```bash
# 1. 确定 Harbor 地址和端口
HARBOR_HOST="192.168.1.100"
HARBOR_PORT="443"

# 2. 创建 Docker 证书目录（用户级别）
if [ "$HARBOR_PORT" = "443" ]; then
    mkdir -p ~/.docker/certs.d/$HARBOR_HOST
    cp ~/harbor-ca.crt ~/.docker/certs.d/$HARBOR_HOST/ca.crt
else
    mkdir -p ~/.docker/certs.d/$HARBOR_HOST:$HARBOR_PORT
    cp ~/harbor-ca.crt ~/.docker/certs.d/$HARBOR_HOST:$HARBOR_PORT/ca.crt
fi

# 3. 将证书添加到系统钥匙串（可选，推荐）
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ~/harbor-ca.crt

# 4. 重启 Docker Desktop
# 方式1: 通过菜单手动重启
# 方式2: 命令行重启
osascript -e 'quit app "Docker"'
open -a Docker
```

#### Windows 开发机

**方式 1: Docker Desktop 设置（推荐）**

1. 打开 Docker Desktop
2. 进入 Settings → Docker Engine
3. 在配置 JSON 中添加（如果端口是 443）:
   ```json
   {
     "insecure-registries": [],
     "registry-mirrors": []
   }
   ```
4. 将 `ca.crt` 复制到: `C:\ProgramData\docker\certs.d\192.168.1.100\ca.crt`
5. 重启 Docker Desktop

**方式 2: 手动配置证书**

```powershell
# 1. 创建证书目录
$HARBOR_HOST = "192.168.1.100"
$HARBOR_PORT = "443"

if ($HARBOR_PORT -eq "443") {
    $CERT_DIR = "C:\ProgramData\docker\certs.d\$HARBOR_HOST"
} else {
    $CERT_DIR = "C:\ProgramData\docker\certs.d\${HARBOR_HOST}:${HARBOR_PORT}"
}

New-Item -ItemType Directory -Force -Path $CERT_DIR

# 2. 复制证书
Copy-Item harbor-ca.crt "$CERT_DIR\ca.crt"

# 3. 重启 Docker Desktop
```

### 步骤 3: 登录 Harbor

```bash
# 如果端口是 443（默认 HTTPS 端口）
docker login 192.168.1.100

# 如果端口不是 443（如 8443）
docker login 192.168.1.100:8443

# 输入凭据
Username: admin
Password: ********

# 登录成功输出
Login Succeeded
```

### 步骤 4: 创建项目（首次使用）

在 Harbor Web 界面操作：

1. 访问 `https://192.168.1.100`（或对应端口）
2. 使用 admin 账号登录
3. 点击 "新建项目"
4. 输入项目名称，如 `myproject`
5. 选择访问级别：
   - **公开**：任何人都可以拉取镜像
   - **私有**：只有项目成员可以访问

### 步骤 5: 推送镜像

```bash
# 1. 准备一个镜像（以 nginx 为例）
docker pull nginx:latest

# 2. 给镜像打标签
# 格式: harbor地址[:端口]/项目名/镜像名:标签
docker tag nginx:latest 192.168.1.100/myproject/nginx:latest

# 如果端口不是 443:
docker tag nginx:latest 192.168.1.100:8443/myproject/nginx:latest

# 3. 推送镜像到 Harbor
docker push 192.168.1.100/myproject/nginx:latest

# 推送成功输出
The push refers to repository [192.168.1.100/myproject/nginx]
...
latest: digest: sha256:... size: 1234
```

### 步骤 6: 拉取镜像

```bash
# 1. 从 Harbor 拉取镜像
docker pull 192.168.1.100/myproject/nginx:latest

# 2. 运行容器
docker run -d --name my-nginx -p 80:80 192.168.1.100/myproject/nginx:latest

# 3. 验证
curl http://localhost
```

### 完整示例：在 Kubernetes 中使用 Harbor

```yaml
# 1. 创建 Docker Registry Secret
apiVersion: v1
kind: Secret
metadata:
  name: harbor-registry
  namespace: default
type: kubernetes.io/dockerconfigjson
data:
  .dockerconfigjson: <base64-encoded-docker-config>

---
# 2. 使用 Secret 拉取镜像
apiVersion: v1
kind: Pod
metadata:
  name: nginx-from-harbor
spec:
  containers:
  - name: nginx
    image: 192.168.1.100/myproject/nginx:latest
  imagePullSecrets:
  - name: harbor-registry
```

创建 Secret 的命令：

```bash
# 创建 Docker Registry Secret
kubectl create secret docker-registry harbor-registry \
  --docker-server=192.168.1.100 \
  --docker-username=admin \
  --docker-password=Harbor12345 \
  --docker-email=admin@example.com \
  -n default
```

### 证书配置快速脚本

为了方便团队成员配置，可以创建一个自动配置脚本：

**Linux/macOS 一键配置脚本** (`setup-harbor-client.sh`):

```bash
#!/bin/bash

HARBOR_HOST="192.168.1.100"
HARBOR_PORT="443"

echo "Harbor 客户端证书配置脚本"
echo "=========================="
echo ""

# 检测操作系统
if [[ "$OSTYPE" == "linux-gnu"* ]]; then
    echo "检测到 Linux 系统"
    if [ "$HARBOR_PORT" = "443" ]; then
        CERT_DIR="/etc/docker/certs.d/$HARBOR_HOST"
    else
        CERT_DIR="/etc/docker/certs.d/$HARBOR_HOST:$HARBOR_PORT"
    fi

    echo "创建证书目录: $CERT_DIR"
    sudo mkdir -p "$CERT_DIR"

    echo "请将 CA 证书内容粘贴，完成后按 Ctrl+D:"
    sudo tee "$CERT_DIR/ca.crt" > /dev/null

    echo ""
    echo "证书已配置，重启 Docker..."
    sudo systemctl restart docker

elif [[ "$OSTYPE" == "darwin"* ]]; then
    echo "检测到 macOS 系统"
    if [ "$HARBOR_PORT" = "443" ]; then
        CERT_DIR="$HOME/.docker/certs.d/$HARBOR_HOST"
    else
        CERT_DIR="$HOME/.docker/certs.d/$HARBOR_HOST:$HARBOR_PORT"
    fi

    echo "创建证书目录: $CERT_DIR"
    mkdir -p "$CERT_DIR"

    echo "请将 CA 证书内容粘贴，完成后按 Ctrl+D:"
    cat > "$CERT_DIR/ca.crt"

    echo ""
    echo "证书已配置，请重启 Docker Desktop"
else
    echo "不支持的操作系统"
    exit 1
fi

echo ""
echo "配置完成！现在可以执行:"
if [ "$HARBOR_PORT" = "443" ]; then
    echo "  docker login $HARBOR_HOST"
else
    echo "  docker login $HARBOR_HOST:$HARBOR_PORT"
fi
```

使用方法：

```bash
# 1. 在 Harbor 服务器上获取证书
cat /opt/harbor/cert/ca.crt

# 2. 在开发机上运行配置脚本
chmod +x setup-harbor-client.sh
./setup-harbor-client.sh

# 3. 粘贴证书内容，按 Ctrl+D
# 4. 脚本自动配置完成
```

### 常见错误和解决方案

#### 错误 1: x509: certificate signed by unknown authority

```bash
Error response from daemon: Get "https://192.168.1.100/v2/":
x509: certificate signed by unknown authority
```

**原因**: Docker 不信任 Harbor 的自签名证书

**解决**:
1. 确认证书已正确放置在 `/etc/docker/certs.d/` 目录
2. 确认目录名是否正确（443 端口不带端口号，其他端口带端口号）
3. 重启 Docker: `sudo systemctl restart docker`

#### 错误 2: unauthorized: authentication required

```bash
Error response from daemon: pull access denied for 192.168.1.100/myproject/nginx,
repository does not exist or may require 'docker login'
```

**原因**: 未登录或项目不存在

**解决**:
1. 执行 `docker login 192.168.1.100`
2. 确认项目已在 Harbor Web 界面创建
3. 确认用户有项目访问权限

#### 错误 3: dial tcp: lookup xxx on xxx:53: no such host

**原因**: DNS 无法解析 Harbor 域名

**解决**: 添加 hosts 映射

```bash
# Linux/macOS
echo "192.168.1.100 harbor.example.com" | sudo tee -a /etc/hosts

# Windows (管理员权限)
echo 192.168.1.100 harbor.example.com >> C:\Windows\System32\drivers\etc\hosts
```

---

##  常见问题

### Q1: 80 端口被占用怎么办？

**A:** 脚本会自动检测并提供两个选项：
1. 使用其他端口（推荐 8080）- Harbor 会自动适配，不影响功能
2. 禁用 HTTP（仅使用 HTTPS）

**选择 1 后:**
```bash
访问地址: http://192.168.1.100:8080
Docker login: docker login 192.168.1.100:443
```

### Q2: 公网 IP 无法访问怎么办？

**A:** 脚本会自动检测并提供修复建议：

```bash
[WARN] 检测到 Harbor 使用公网 IP: 1.2.3.4
[WARN] 本机内网 IP: 192.168.1.100

公网 IP 回环访问可能存在问题，建议:
1. 在 /etc/hosts 添加映射: echo '192.168.1.100 1.2.3.4' >> /etc/hosts
2. 或使用内网 IP 重新配置 Harbor
3. 或配置 NAT 回环 (需要网络设备支持)

是否自动添加 hosts 映射? [y/N]: y
[INFO] 已添加 hosts 映射，重新测试连接...
[INFO] ✓ 修复后访问正常
```

### Q3: 如何升级 Harbor？

**A:** 保留数据升级：

```bash
# 1. 卸载旧版本（保留数据）
./harbor_uninstall.sh --force

# 2. 安装新版本
./harbor_install.sh harbor-offline-installer-v2.15.0.tgz

# 3. 配置时使用相同的数据目录
数据目录 [默认: /data]: /data

# Harbor 会自动迁移数据库
```

### Q4: 忘记管理员密码怎么办？

**A:** 查看配置文件：

```bash
# 查看配置文件
sudo cat /opt/harbor/harbor/harbor.yml | grep harbor_admin_password

# 或者重置密码（需要重启 Harbor）
cd /opt/harbor/harbor
docker compose stop
# 修改 harbor.yml 中的 harbor_admin_password
./prepare
docker compose start
```

### Q5: 如何迁移 Harbor 到另一台服务器？

**A:** 完整迁移步骤：

```bash
# 源服务器
# 1. 停止 Harbor
cd /opt/harbor/harbor && docker compose stop

# 2. 备份数据目录
tar -czf harbor-data-backup.tar.gz /data

# 3. 备份配置
tar -czf harbor-config-backup.tar.gz /opt/harbor/cert /opt/harbor/harbor/harbor.yml

# 目标服务器
# 4. 恢复数据
tar -xzf harbor-data-backup.tar.gz -C /

# 5. 运行安装脚本，使用相同的配置

# 6. 恢复证书（可选，或重新生成）
tar -xzf harbor-config-backup.tar.gz -C /
```

### Q6: Docker Compose 命令不存在？

**A:** 脚本会自动检测并兼容：

```bash
# 如果你的系统使用 docker compose (插件模式)
docker compose version

# 脚本会自动创建兼容性链接
# 或者手动创建：
echo '#!/bin/bash' > /usr/local/bin/docker-compose
echo 'docker compose "$@"' >> /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose
```

---

## 文件结构

```
.
├── harbor_install.sh          # Harbor 安装脚本
├── harbor_uninstall.sh        # Harbor 卸载脚本
└── README.md                  # 本文档

安装后的目录结构:
/opt/harbor/
├── harbor/                    # Harbor 程序目录
│   ├── harbor.yml            # Harbor 配置文件
│   ├── docker-compose.yml    # Docker Compose 配置
│   ├── prepare               # 配置生成脚本
│   └── install.sh            # Harbor 安装脚本
├── cert/                      # SSL 证书目录
│   ├── ca.crt                # CA 证书
│   ├── ca.key                # CA 私钥
│   ├── server.crt            # 服务器证书
│   └── server.key            # 服务器私钥
└── harbor-offline-installer-*.tgz  # 离线安装包（可删除）

/data/                         # 数据目录（默认）
├── database/                  # PostgreSQL 数据库
├── redis/                     # Redis 数据
├── registry/                  # 镜像存储
└── job_logs/                  # 任务日志
```

---

## 🔒 安全建议

1. **修改默认密码**
   - 安装后立即修改 admin 密码
   - 使用强密码（建议 16 位以上，包含大小写字母、数字、特殊字符）

2. **证书管理**
   - 生产环境建议使用受信任的 CA 签发的证书
   - 定期更新证书（自签证书有效期 10 年）
   - 不要泄露 CA 私钥

3. **网络安全**
   - 使用防火墙限制访问 IP
   - 禁用 HTTP，仅使用 HTTPS
   - 配置 Harbor 的安全扫描功能

4. **数据备份**
   - 定期备份数据目录（/data）
   - 备份配置文件（harbor.yml）
   - 备份证书文件

5. **权限控制**
   - Harbor 配置文件已设置为 600 权限
   - 仅 root 用户可读
   - 不要随意修改文件权限

---

## 贡献

欢迎提交 Issue 和 Pull Request！

### 开发建议

- 遵循 Shell 脚本最佳实践
- 添加充分的注释
- 测试多种场景（在线/离线、不同操作系统等）
- 更新 README 文档

---

## 许可证

MIT License

Copyright (c) 2025 5372604@qq.com

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

## 联系方式

- 作者: 5372604@qq.com
- Harbor 官方文档: https://goharbor.io/docs/
- Harbor GitHub: https://github.com/goharbor/harbor

---

## 致谢

- [Harbor](https://goharbor.io/) - 开源的云原生镜像仓库
- [Docker](https://www.docker.com/) - 容器化平台
- 所有贡献者和使用者

---

## ⭐ Star History

如果这个项目对你有帮助，请给个 Star ⭐️ 支持一下！

---

**最后更新**: 2025-11-07
**版本**: 2.0
**测试环境**: BigCloud Enterprise Linux, CentOS 7/8, Ubuntu 20.04/22.04
