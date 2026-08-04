
# NSMonitor

一个面向 Debian、Ubuntu 等 Linux 系统的 NodeSeek RSS 关键词监控工具。

NSMonitor 会定时读取 NodeSeek RSS，在帖子标题或链接中发现指定关键词后，通过 Telegram Bot 发送提醒。安装完成后，可以执行 `nsmonitor` 进入终端交互式管理菜单。

## 主要功能

- 监控 NodeSeek RSS
- 支持多个监控关键词
- 支持多个排除关键词
- 关键词匹配不区分大小写
- 通过 Telegram Bot 发送消息
- 支持首次启动静默初始化
- Telegram 发送失败时保留未读状态并在后续扫描中重试
- 自动保存已处理帖子，避免重复通知
- 自动限制历史记录数量
- 支持 RSS 和 Telegram 请求重试
- 支持 RSS 连接测试
- 支持 Telegram Bot 和 Chat ID 测试
- 支持手动执行一次扫描
- 支持只测试关键词匹配而不发送消息
- 支持 systemd 服务管理
- 支持开机自动启动
- 支持实时日志和历史日志
- 支持配置与运行状态备份、恢复
- 支持保留数据卸载或完全卸载
- 提供 `nsmonitor` 交互式管理菜单
- 提供常用的非交互命令

## 运行要求

推荐使用以下操作系统：

- Debian 11
- Debian 12
- Debian 13
- Ubuntu 20.04
- Ubuntu 22.04
- Ubuntu 24.04
- 其他使用 APT 软件包管理器的 Debian 系发行版

安装程序会自动安装：

- Python 3
- Python venv
- Python pip
- curl
- ca-certificates
- curl_cffi

安装过程需要 root 权限。

## 一键安装

使用下面的命令下载最新版安装脚本并启动交互式安装：

    bash -c 'set -Eeuo pipefail; tmp="$(mktemp /tmp/nsmonitor.XXXXXX.sh)"; cleanup(){ rm -f "$tmp"; }; trap cleanup EXIT; curl -fL --retry 3 --connect-timeout 15 "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh" -o "$tmp"; chmod 700 "$tmp"; if [ "$(id -u)" -eq 0 ]; then "$tmp" install; elif command -v sudo >/dev/null 2>&1; then sudo "$tmp" install; else echo "错误：请使用 root 用户运行，或先安装 sudo。"; exit 1; fi'

该命令会依次执行以下操作：

1. 将安装脚本下载到 `/tmp` 临时目录。
2. 为临时脚本添加执行权限。
3. 请求 root 权限。
4. 启动 NSMonitor 安装程序。
5. 交互式收集监控配置。
6. 安装完成后自动删除临时脚本。

安装过程中会要求填写：

- NodeSeek 监控关键词
- Telegram Bot Token
- Telegram Chat ID
- RSS 扫描间隔
- 首次启动是否静默初始化

安装完成后，执行以下命令进入管理菜单：

    nsmonitor

## 使用 wget 一键安装

如果系统已经安装 `wget`，也可以使用：

    bash -c 'set -Eeuo pipefail; tmp="$(mktemp /tmp/nsmonitor.XXXXXX.sh)"; cleanup(){ rm -f "$tmp"; }; trap cleanup EXIT; wget -qO "$tmp" "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh"; chmod 700 "$tmp"; if [ "$(id -u)" -eq 0 ]; then "$tmp" install; elif command -v sudo >/dev/null 2>&1; then sudo "$tmp" install; else echo "错误：请使用 root 用户运行，或先安装 sudo。"; exit 1; fi'

## 手动安装

如果一键安装失败，可以手动下载安装脚本。

使用 curl 下载：

    curl -fL \
      "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh" \
      -o nsmonitor.sh

或者使用 wget 下载：

    wget -O nsmonitor.sh \
      "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh"

添加执行权限：

    chmod +x nsmonitor.sh

检查 Bash 语法：

    bash -n nsmonitor.sh

如果语法检查没有输出，表示 Bash 语法检查通过。

执行安装：

    sudo ./nsmonitor.sh install

如果当前已经是 root 用户，也可以执行：

    ./nsmonitor.sh install

安装完成后进入管理菜单：

    nsmonitor

## 首次安装配置

首次安装时，程序会依次询问以下内容。

### 监控关键词

关键词之间使用英文逗号分隔。

例如：

    vps,debian,linux

只要帖子标题或链接命中其中任意一个关键词，就会触发通知。

关键词匹配不区分英文字母大小写。例如，以下内容会被视为同一个关键词：

    VPS
    vps
    Vps

### Telegram Bot Token

Telegram Bot Token 的格式通常类似：

    1234567890:AAExampleTokenValue

请勿将真实 Token 上传到 GitHub、论坛、聊天群或其他公开位置。

### Telegram Chat ID

私聊 Chat ID 通常类似：

    123456789

群组或频道 Chat ID 可能类似：

    -1001234567890

如果向群组发送通知，请确保：

- Telegram Bot 已加入目标群组；
- Bot 有发送消息的权限；
- Chat ID 填写正确。

### 扫描间隔

扫描间隔单位为秒，最低不能低于 20 秒。

例如每 120 秒扫描一次：

    120

不建议将扫描间隔设置得过低，以免对 RSS 服务产生过多请求。

### 首次静默初始化

当该设置为 `true` 时，程序第一次运行会记录 RSS 中已经存在的帖子，但不会将这些旧帖子发送到 Telegram。

推荐设置：

    true

如果设置为 `false`，首次启动时可能会发送 RSS 中当前已有且符合关键词的帖子。

## Telegram Bot 配置

### 创建 Telegram Bot

1. 在 Telegram 中搜索 `@BotFather`。
2. 向 BotFather 发送 `/newbot`。
3. 根据提示设置 Bot 名称和用户名。
4. 保存 BotFather 返回的 Bot Token。
5. 将 Bot Token 填入 NSMonitor。

### 获取 Chat ID

获取 Chat ID 的方法有多种。

对于 Telegram 私聊，可以：

1. 先向自己的 Bot 发送一条消息。
2. 在浏览器中访问以下地址：

       https://api.telegram.org/bot你的BotToken/getUpdates

3. 在返回结果中查找：

       "chat": {
         "id": 123456789
       }

其中的 `id` 就是 Chat ID。

对于群组或频道，Chat ID 通常是负数，并且可能以 `-100` 开头。

### 测试 Telegram

安装完成后进入管理菜单：

    nsmonitor

选择：

    10. 测试 Telegram

也可以直接执行：

    nsmonitor test-telegram

测试成功后，目标 Telegram 会收到一条 NSMonitor 测试消息。

## 交互式管理菜单

安装完成后执行：

    nsmonitor

即可进入交互式管理菜单。

菜单包含以下功能：

    0. 退出

    1. 安装 / 更新 / 修复
    2. 修改监控关键词
    3. 修改排除关键词
    4. 修改 Telegram 配置
    5. 修改 RSS 地址
    6. 修改扫描间隔
    7. 高级配置
    8. 查看当前配置

    9. 测试 RSS
    10. 测试 Telegram
    11. 正式扫描一次
    12. 仅测试关键词匹配

    13. 启动服务
    14. 停止服务
    15. 重启服务
    16. 查看运行状态
    17. 日志管理

    18. 启用开机自动启动
    19. 禁用开机自动启动
    20. 清空已处理记录
    21. 备份配置和状态
    22. 恢复配置和状态
    23. 卸载

## 命令行用法

### 显示帮助

    nsmonitor help

### 显示版本

    nsmonitor version

### 进入管理菜单

    nsmonitor

或者：

    nsmonitor menu

### 安装、更新或修复

    nsmonitor install

也可以使用：

    nsmonitor update

或者：

    nsmonitor repair

请注意，当前版本的 `update` 表示使用本机现有的管理脚本进行覆盖安装或修复，不会自动从 GitHub 下载最新版本。

如需更新到 GitHub 最新版本，请参阅“更新 NSMonitor”章节。

### 查看服务状态

    nsmonitor status

### 启动服务

    nsmonitor start

### 停止服务

    nsmonitor stop

### 重启服务

    nsmonitor restart

### 查看实时日志

    nsmonitor logs

按 `Ctrl+C` 退出实时日志。

### 查看当前配置

    nsmonitor config

Telegram Bot Token 会被脱敏显示。

### 测试 RSS

    nsmonitor test-rss

该命令会测试：

- RSS 网络连接
- HTTP 请求状态
- TLS 连接
- RSS XML 解析
- 是否能够成功解析帖子

### 测试 Telegram

    nsmonitor test-telegram

该命令会：

1. 调用 Telegram `getMe` 接口验证 Bot Token。
2. 向指定 Chat ID 发送测试消息。

### 手动扫描一次

    nsmonitor scan

该操作会执行一次正式扫描。

如果发现符合条件的新帖子，会发送 Telegram 通知并将发送成功的帖子记录为已处理。

### 启用开机启动

    nsmonitor enable

### 禁用开机启动

    nsmonitor disable

### 备份配置和状态

    nsmonitor backup

### 卸载

    nsmonitor uninstall

## 关键词匹配规则

程序默认检查：

- 帖子标题
- 帖子链接

监控关键词之间是“任意命中”关系。

例如配置：

    voxi,vps,debian

以下任意一种情况都会触发匹配：

- 标题中包含 `voxi`
- 标题中包含 `vps`
- 标题中包含 `debian`
- 链接中包含以上任意关键词

匹配不区分大小写。

## 排除关键词

排除关键词用于过滤不需要的帖子。

例如监控关键词设置为：

    vps,server

排除关键词设置为：

    求购,已售,广告

如果帖子同时命中监控关键词和排除关键词，将不会发送通知。

修改排除关键词的方法：

1. 执行：

       nsmonitor

2. 选择：

       3. 修改排除关键词

3. 多个关键词使用英文逗号分隔。

清空排除关键词时，根据菜单提示输入：

    clear

## 首次初始化和消息去重

NSMonitor 使用状态文件保存已经处理过的帖子 ID。

默认状态文件：

    /opt/nsmonitor/state.json

当首次静默初始化开启时：

1. 第一次扫描会读取当前 RSS。
2. 当前已有帖子会被记录为已处理。
3. 不会发送旧帖通知。
4. 后续发现的新帖子才会触发通知。

服务普通重启不会再次进入首次静默模式，因此不会因为重启而自动跳过服务停止期间出现的新帖子。

只有在状态文件不存在或被清空时，才会重新按照首次静默配置进行初始化。

## Telegram 发送失败处理

如果某篇帖子符合关键词，但 Telegram 消息发送失败：

- 该帖子不会立即标记为已处理；
- 下一轮扫描时会继续尝试发送；
- 日志中会记录发送失败原因。

如果发送成功：

- 帖子会立即写入状态文件；
- 后续扫描不会重复发送。

## 高级配置

高级配置可以在管理菜单中修改。

执行：

    nsmonitor

然后选择：

    7. 高级配置

可修改以下项目：

### 请求超时时间

控制 RSS 和 Telegram 网络请求的超时时间。

默认值：

    20

单位为秒，最低为 5 秒。

### 首次静默初始化

默认值：

    true

设置为 `true` 时，状态文件不存在后的第一次扫描不会发送旧帖。

### TLS 证书验证

默认值：

    true

不建议关闭 TLS 验证。只有在确认系统证书或特殊网络环境导致问题时才考虑临时关闭。

### Telegram 链接预览

默认值：

    true

开启后，Telegram 可能会为帖子链接生成网页预览。

### 最大历史记录数量

默认值：

    5000

超过限制后，程序只保留最近的历史记录。

### RSS 请求重试次数

默认值：

    3

允许范围为 1 到 10。

### Telegram 请求重试次数

默认值：

    3

允许范围为 1 到 10。

### 日志级别

默认值：

    INFO

可选值：

    DEBUG
    INFO
    WARNING
    ERROR
    CRITICAL

## 配置文件

配置文件位于：

    /opt/nsmonitor/config.json

配置内容大致如下：

    {
      "rss_url": "https://rss.nodeseek.com/",
      "keywords": [
        "voxi",
        "vps"
      ],
      "exclude_keywords": [],
      "tg_token": "你的 Telegram Bot Token",
      "tg_chat_id": "你的 Telegram Chat ID",
      "poll_seconds": 120,
      "request_timeout": 20,
      "bootstrap_silent": true,
      "verify_tls": true,
      "max_seen": 5000,
      "user_agent": "Mozilla/5.0",
      "telegram_preview": true,
      "log_level": "INFO",
      "fetch_retries": 3,
      "telegram_retries": 3
    }

建议优先通过 `nsmonitor` 管理菜单修改配置，不建议直接编辑 JSON 文件。

如果确实需要手动编辑，可以执行：

    nano /opt/nsmonitor/config.json

修改完成后重启服务：

    nsmonitor restart

配置文件中包含 Telegram Bot Token，请勿将其上传到公开仓库。

## 文件目录

安装完成后的主要文件如下：

    /opt/nsmonitor/
    ├── manager.sh
    ├── nsmonitor.py
    ├── config.json
    ├── state.json
    ├── version
    └── .venv/

管理命令：

    /usr/local/bin/nsmonitor

systemd 服务文件：

    /etc/systemd/system/nsmonitor.service

备份目录：

    /root/nsmonitor-backups/

### 文件说明

`/opt/nsmonitor/manager.sh`

- 交互式管理菜单
- 安装、更新和修复逻辑
- 配置管理
- 服务管理
- 日志管理
- 备份与恢复
- 卸载逻辑

`/opt/nsmonitor/nsmonitor.py`

- RSS 请求与解析
- 关键词匹配
- Telegram 通知
- 状态记录
- 请求重试
- 单次扫描与持续运行

`/opt/nsmonitor/config.json`

- 用户配置
- Telegram Bot Token
- Telegram Chat ID
- 关键词
- RSS 地址
- 扫描间隔
- 高级参数

`/opt/nsmonitor/state.json`

- 首次初始化状态
- 已处理帖子 ID
- 最后扫描时间
- 最后扫描结果
- 最后错误信息

## systemd 服务管理

服务名称：

    nsmonitor.service

除 `nsmonitor` 命令外，也可以直接使用 systemctl。

查看状态：

    systemctl status nsmonitor.service --no-pager

启动服务：

    systemctl start nsmonitor.service

停止服务：

    systemctl stop nsmonitor.service

重启服务：

    systemctl restart nsmonitor.service

启用开机启动：

    systemctl enable nsmonitor.service

禁用开机启动：

    systemctl disable nsmonitor.service

查看最近 100 行日志：

    journalctl -u nsmonitor.service -n 100 --no-pager

查看实时日志：

    journalctl -u nsmonitor.service -f

查看今天的日志：

    journalctl -u nsmonitor.service --since today --no-pager

## 更新 NSMonitor

当前版本采用重新下载最新版安装脚本并覆盖更新的方式。

更新时会保留：

- `/opt/nsmonitor/config.json`
- `/opt/nsmonitor/state.json`

使用下面的命令下载 GitHub 最新版本并执行更新：

    bash -c 'set -Eeuo pipefail; tmp="$(mktemp /tmp/nsmonitor.XXXXXX.sh)"; cleanup(){ rm -f "$tmp"; }; trap cleanup EXIT; curl -fL --retry 3 --connect-timeout 15 "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh" -o "$tmp"; chmod 700 "$tmp"; if [ "$(id -u)" -eq 0 ]; then "$tmp" install; elif command -v sudo >/dev/null 2>&1; then sudo "$tmp" install; else echo "错误：请使用 root 用户运行，或先安装 sudo。"; exit 1; fi'

安装程序检测到现有安装后，会提示：

    检测到已经安装，将更新或修复程序文件。
    现有配置和历史记录默认会保留。
    继续更新/修复吗？ [y/N]:

输入：

    y

即可继续。

更新完成后检查版本：

    nsmonitor version

查看服务状态：

    nsmonitor status

## 备份

进入管理菜单：

    nsmonitor

选择：

    21. 备份配置和状态

也可以执行：

    nsmonitor backup

备份默认保存在：

    /root/nsmonitor-backups/

备份文件名类似：

    nsmonitor-backup-20260804-120000.tar.gz

备份内容包括：

- 配置文件
- 状态文件
- 程序版本信息

由于备份中可能包含 Telegram Bot Token，请妥善保管，不要上传到公开位置。

## 恢复

恢复功能目前通过交互式菜单使用。

执行：

    nsmonitor

选择：

    22. 恢复配置和状态

然后输入备份文件的完整路径，例如：

    /root/nsmonitor-backups/nsmonitor-backup-20260804-120000.tar.gz

恢复前，程序会要求再次确认。

恢复完成后会验证配置。如果配置验证通过，并且服务在恢复前处于运行状态，程序会重新启动服务。

## 清空已处理记录

进入管理菜单：

    nsmonitor

选择：

    20. 清空已处理记录

清空状态前，请注意 `bootstrap_silent` 的设置。

如果设置为：

    true

清空后下一轮会静默记录 RSS 中现有帖子，不会发送旧帖。

如果设置为：

    false

清空后下一轮可能会发送 RSS 中当前已有且符合关键词的帖子。

## 卸载

执行：

    nsmonitor uninstall

也可以进入菜单：

    nsmonitor

然后选择：

    23. 卸载

卸载时有两种方式。

### 保留配置和历史记录

该方式会删除：

- systemd 服务
- Python 监控程序
- 管理脚本
- Python 虚拟环境
- `nsmonitor` 管理命令

但保留：

- `config.json`
- `state.json`
- 版本文件
- `/opt/nsmonitor` 数据目录

以后重新安装时可以继续使用原配置和历史记录。

### 完全卸载

该方式会删除：

- systemd 服务
- 管理命令
- Python 监控程序
- Python 虚拟环境
- Telegram 配置
- 关键词配置
- 所有历史记录
- 整个 `/opt/nsmonitor` 目录

完全卸载需要输入：

    DELETE

进行二次确认。

## 常见问题

### 安装完成后提示 nsmonitor: command not found

首先检查安装是否完整完成。

管理命令应位于：

    /usr/local/bin/nsmonitor

检查文件：

    ls -l /usr/local/bin/nsmonitor

如果文件不存在，请重新下载安装脚本并执行：

    sudo ./nsmonitor.sh install

如果文件存在但当前终端暂时无法识别，可以执行：

    hash -r

然后重试：

    nsmonitor

也可以直接执行：

    /usr/local/bin/nsmonitor

### 输入关键词后提示 Telegram Bot Token 不能为空

早期版本存在首次配置过程中提前执行 Telegram 完整验证的问题。

请确保使用最新版本：

    https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh

重新下载最新版脚本并执行安装或修复。

如果此前安装已经中断，并且是全新安装、没有需要保留的配置，可以清理残留：

    systemctl disable --now nsmonitor.service 2>/dev/null || true
    rm -f /etc/systemd/system/nsmonitor.service
    rm -f /usr/local/bin/nsmonitor
    rm -rf /opt/nsmonitor
    systemctl daemon-reload

然后重新执行一键安装。

### 服务无法启动

查看服务状态：

    nsmonitor status

查看最近日志：

    journalctl -u nsmonitor.service -n 100 --no-pager

常见原因包括：

- Telegram Bot Token 错误
- Telegram Chat ID 错误
- JSON 配置文件格式错误
- RSS 地址不可访问
- DNS 或网络异常
- Python 虚拟环境损坏

可以执行安装或修复：

    nsmonitor repair

如果本机管理脚本可能不是最新版，建议重新从 GitHub 下载最新版执行安装。

### RSS 测试失败

执行：

    nsmonitor test-rss

检查服务器能否访问 RSS：

    curl -I https://rss.nodeseek.com/

检查 DNS：

    getent hosts rss.nodeseek.com

检查系统时间：

    timedatectl status

检查 CA 证书：

    apt-get install --reinstall ca-certificates

### Telegram 测试失败

执行：

    nsmonitor test-telegram

检查 Telegram API 是否可访问：

    curl -I https://api.telegram.org/

常见原因包括：

- Bot Token 错误
- Chat ID 错误
- 尚未向 Bot 发送过消息
- Bot 未加入目标群组
- Bot 没有群组发言权限
- 服务器网络无法访问 Telegram
- DNS 或 TLS 连接异常

### 修改配置后没有生效

通过管理菜单修改配置时，如果服务正在运行，程序会自动重启服务。

如果手动编辑了配置文件，需要执行：

    nsmonitor restart

然后查看状态：

    nsmonitor status

### 收不到新帖子通知

依次检查：

    nsmonitor test-rss
    nsmonitor test-telegram
    nsmonitor status
    nsmonitor logs

同时确认：

- 关键词使用英文逗号分隔；
- 关键词确实出现在帖子标题或链接中；
- 帖子没有命中排除关键词；
- 帖子不是已经处理过的历史帖子；
- Telegram Bot 具有发送权限；
- 服务处于运行状态。

### 重启服务后会不会漏报

正常情况下不会。

首次静默模式只在状态文件不存在或被清空时生效。普通服务重启不会重新进入首次静默模式。

服务停止期间出现的新帖子，只要重新启动后仍存在于 RSS 中，就会被识别并发送。

### Telegram 发送失败后会不会永久漏报

不会立即标记为已处理。

Telegram 发送失败时，该帖子会保留为未处理状态，程序将在后续扫描中继续尝试。

### 会不会重复发送同一篇帖子

发送成功后，帖子 ID 会写入：

    /opt/nsmonitor/state.json

后续扫描不会重复发送。

如果手动删除或清空状态文件，帖子可能会被重新识别。

## 安全说明

### Telegram Token

Telegram Bot Token 保存在：

    /opt/nsmonitor/config.json

配置文件权限默认设置为：

    600

不要执行以下操作：

- 将真实配置文件提交到 GitHub
- 将真实 Bot Token 发布到 README
- 将备份文件上传到公开网盘或公开仓库
- 在截图中暴露完整 Token
- 将 Token 发送给不可信的第三方

如果 Token 已经泄露，请立即在 BotFather 中撤销并重新生成。

### GitHub 仓库

本仓库只应包含安装脚本、README、许可证和其他公开文档。

不要上传以下运行文件：

    config.json
    state.json
    .env
    .venv/
    nsmonitor-backup-*.tar.gz

推荐在仓库中添加 `.gitignore`：

    config.json
    state.json
    .env
    *.env
    *.secret
    .venv/
    venv/
    __pycache__/
    *.pyc
    *.log
    *.tar.gz
    *.zip
    .vscode/
    .idea/
    .DS_Store
    Thumbs.db

### 一键安装安全提示

一键安装会下载并以 root 权限执行 GitHub 上的脚本。

执行前可以先查看源代码：

    https://github.com/Wucat109/nsmonitor/blob/main/nsmonitor.sh

也可以先下载，不立即运行：

    curl -fL \
      "https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh" \
      -o nsmonitor.sh

查看内容：

    less nsmonitor.sh

检查 Bash 语法：

    bash -n nsmonitor.sh

确认无误后再安装：

    sudo ./nsmonitor.sh install

## 开发与检查

克隆仓库：

    git clone https://github.com/Wucat109/nsmonitor.git
    cd nsmonitor

添加执行权限：

    chmod +x nsmonitor.sh

检查 Bash 语法：

    bash -n nsmonitor.sh

安装 ShellCheck：

    sudo apt-get update
    sudo apt-get install -y shellcheck

执行 ShellCheck：

    shellcheck nsmonitor.sh

由于脚本中包含较长的 Python heredoc，ShellCheck 可能产生部分需要人工判断的提示。

检查文件格式：

    file nsmonitor.sh

如果文件包含 Windows CRLF 换行，可以转换：

    sed -i 's/\r$//' nsmonitor.sh

## 项目地址

GitHub 仓库：

    https://github.com/Wucat109/nsmonitor

安装脚本：

    https://github.com/Wucat109/nsmonitor/blob/main/nsmonitor.sh

Raw 下载地址：

    https://raw.githubusercontent.com/Wucat109/nsmonitor/main/nsmonitor.sh

问题反馈：

    https://github.com/Wucat109/nsmonitor/issues

## 版本说明

当前版本：

    v1.0.1

主要功能：

- NodeSeek RSS 关键词监控
- Telegram Bot 通知
- 监控关键词与排除关键词
- 首次静默初始化
- 发送失败自动重试
- systemd 服务管理
- `nsmonitor` 交互菜单
- 配置和状态备份恢复
- 安装、修复与卸载

v1.0.1 修复内容：

- 修复首次配置关键词时提前验证 Telegram 配置的问题
- 支持首次安装过程中分步骤保存配置
- 正式启动服务时仍然执行完整 Telegram 配置验证

## 免责声明

本项目与 NodeSeek、Telegram 及其运营方没有官方关联。

请合理设置扫描间隔，避免向目标 RSS 服务发送过于频繁的请求。使用本项目所产生的风险和责任由使用者自行承担。
