# singbox

一个 sing-box 多协议节点管理脚本，支持 **Debian / Ubuntu、AlmaLinux/RHEL 兼容发行版（systemd）** 和 **Alpine Linux（OpenRC）**：一键安装 sing-box 内核，通过交互菜单添加、查看、删除节点，自动识别服务器公网 IP 并生成客户端分享链接，还可以把一台 VPS 设置成**中转**（流量转到落地服务器）或做**端口转发**。安装后输入 `sb` 就能打开管理菜单。

除了交互菜单，同样的流程也能用 `sb add <协议> [--选项]` 一条命令跑完（不用回答任何问题），适合批量部署。节点类型包括 VLESS Reality、VLESS + TLS（标准 TCP + TLS，不带 Vision，可开多路复用）、VMess、Hysteria2、TUIC、AnyTLS、Shadowsocks、Trojan 和 Argo（Cloudflare Tunnel）；Reality 的 SNI 可以按 VPS 出口地区、分类或自定义列表扫描，并从本机逐台验证 TLS 1.3 / X25519 / 证书 / HTTP/2；TLS 协议支持每个节点独立自签证书；所有节点都能当落地或中转入口；还可以把节点链接推送到 Telegram，并用 Telegram 机器人远程管理。

> 下面所有代码块里的命令都可以整行复制直接运行，不需要去掉任何序号或提示符。请先切换到 root：

```bash
sudo -i
```

## 安装

### Debian / Ubuntu

```bash
curl -fsSL -H 'Accept: application/vnd.github.raw' -o singbox-manager.sh "https://api.github.com/repos/bossangs/singbox/contents/singbox-manager.sh?ref=main&cache=$(date +%s)-$RANDOM"
chmod +x singbox-manager.sh
./singbox-manager.sh install
```

### AlmaLinux

以 root 运行。若系统没有 `curl` 命令，先用 DNF 安装；下载使用 GitHub API 的原始文件响应，避免拿到缓存中的旧版安装器。安装器会自动通过 DNF 安装其余依赖和 sing-box RPM 包：

```bash
command -v curl >/dev/null 2>&1 || dnf install -y curl
curl -fsSL -H 'Accept: application/vnd.github.raw' -o singbox-manager.sh "https://api.github.com/repos/bossangs/singbox/contents/singbox-manager.sh?ref=main&cache=$(date +%s)-$RANDOM"
chmod +x singbox-manager.sh
./singbox-manager.sh install
```

### Alpine Linux

Alpine 默认没有 bash 和 curl，先装上这两个，其余步骤一样：

```bash
apk add bash curl
curl -fsSL -H 'Accept: application/vnd.github.raw' -o singbox-manager.sh "https://api.github.com/repos/bossangs/singbox/contents/singbox-manager.sh?ref=main&cache=$(date +%s)-$RANDOM"
chmod +x singbox-manager.sh
./singbox-manager.sh install
```

装好后打开管理菜单：

```bash
sb
```

`install` 会做这些事：

- 安装依赖。Debian / Ubuntu 用 apt 装 `ca-certificates curl jq openssl iproute2`；AlmaLinux 用 DNF 装 `ca-certificates jq openssl iproute unzip`（仅在没有 `curl` 命令时额外安装 curl）；Alpine 用 apk 装 `bash ca-certificates curl jq openssl iproute2 coreutils findutils tar grep sed openrc`（Alpine 自带的是精简版工具，脚本需要完整版）
- 先检查服务器上有没有其他 sing-box 一键脚本（见下文“已装过其他 sing-box 脚本”），有的话直接停下，不改动任何文件
- 如果还没有 sing-box，安装最新版内核，最新版本号直接从 GitHub 发布页读取，不受 GitHub API 次数限制：
  - Debian / Ubuntu：用官方安装脚本 `https://sing-box.app/install.sh` 装官方 deb 包；AlmaLinux：用该官方脚本安装 RPM 包；两者失败时都改用官方发布的压缩包
  - Alpine：依次尝试官方发布的压缩包（musl 版，装到 `/usr/bin/sing-box`）→ 官方 apk 包 → Alpine 软件源里的 sing-box。官方 apk 包在 Alpine 3.21 等较老版本上会报 `IO ERROR`，所以优先用压缩包。每一步装完都会实际运行一次 sing-box 确认能用，才算成功
  - 如果 `/usr/bin/sing-box` 已经存在（例如你自己从官方压缩包装好的），就直接使用它，只创建配置、服务和快捷命令
- 生成初始配置 `/etc/sing-box/config.json`；如果官方安装包带了示例节点，会先备份再移除（见“注意事项”）
- 校验配置，设置开机自启并启动 `sing-box` 服务（Debian / Ubuntu / AlmaLinux 用 systemd，Alpine 用 OpenRC）
- 自动应用与 `sb bbr` 相同的低延迟内核参数（BBR + fq + TCP Fast Open 等，见“服务器 TCP BBR”）；内核没有 `bbr`、OpenVZ / LXC 等容器、`/proc/sys` 只读，或已有内容不同的 `/etc/sysctl.d/99-custom.conf` 时自动跳过，不影响安装。不需要时用 `./singbox-manager.sh install --no-bbr`
- 创建快捷命令 `sb`（`/usr/local/bin/sb`），并创建直接添加 Shadowsocks 的 `sb5`（`/usr/local/bin/sb5`）；若 `sb5` 已被其他文件或命令占用，不会覆盖

## 支持的协议

| 菜单 | 协议 | 传输 | 默认端口 | 说明 |
| --- | --- | --- | --- | --- |
| 1（菜单 1 默认项） | 本机 VLESS + Reality + Vision 入站 | TCP | 443 | 自动生成本机 UUID、Reality 密钥对和 short_id；可设置 SNI 并选择客户端 TLS 指纹，默认 SNI 为 `www.bing.com` |
| 2 | Hysteria2 | UDP | 8443 | 使用自签证书 |
| 3 | TUIC | UDP | 9443 | 拥塞控制 `bbr`，ALPN `h3`，使用自签证书 |
| 4 | AnyTLS | TCP | 10443 | 使用自签证书；可选多个 TLS 指纹 |
| 5 | Shadowsocks | TCP | 11443 | 支持 `aes-128-gcm`（默认）、`aes-256-gcm`、`chacha20-ietf-poly1305`、`2022-blake3-aes-128-gcm`、`2022-blake3-aes-256-gcm` |
| 6 | Telegram SOCKS5 | TCP | 1080 | sing-box SOCKS5 入站，自动生成用户名和密码；**不支持 MTProto** |
| 20 / 菜单 1 选项 7 | 本机 VLESS + TLS 入站（Xray） | TCP | 8443 | 必须填写解析到本服务器的域名；连接地址、TLS/SNI 和证书都使用该域名 |
| 26 / 菜单 1 选项 8 | VMess AEAD | TCP | 10086 | 标准 VMess `vmess://` 分享链接；`alterId=0`，不启用 TLS，连接到本机公网地址 |
| 27 / 菜单 1 选项 9 | Trojan | TCP | 20443 | TLS + 密码；每个节点独立自签证书（也可以用已有证书），自签时分享链接自动带 `allowInsecure=1` |
| 35 / 菜单 1 选项 11 | VLESS + TLS（sing-box，不带 Vision） | TCP | 443 | 标准 `type: "vless"` + TLS，**不带** `flow`，因此支持 sing-box 多路复用（`--mux` / `sb mux on`）；每个节点独立自签证书或使用已有证书；与菜单 20 的 Xray VLESS + TLS 是两套不同实现 |
| 28 / 菜单 1 选项 10 | Argo（Cloudflare Tunnel） | WebSocket（本机只监听 `127.0.0.1`） | 18080 | 安装 `cloudflared`，本机建 VMess 或 VLESS WebSocket 入站，再由 Cloudflare 隧道对外；支持快速隧道（`trycloudflare.com`）和命名隧道（Token + 自己的域名） |

> 菜单 **29** 是 Reality SNI 扫描，菜单 **30 / 31** 是 Telegram 机器人管理与链接推送，菜单 **34** 是多路复用开关，菜单 **35** 是 VLESS + TLS（可开多路复用），菜单 **36** 是导入 Clash / mihomo 配置，详见后面对应章节。

UUID、密码、密钥等凭据全部在添加节点时随机生成，脚本里没有写死任何密码。
菜单 **1** 的单个入站选择器可选上面 10 种本机入站协议（含 Trojan、Argo 和 VLESS + TLS），也可选 Xray VLESS + TLS；菜单 **2–6**、**20**、**26–28**、**35** 是对应协议的快捷添加项。VMess 使用标准 AEAD（`alterId=0`）和 TCP 直连，不启用 TLS。
Telegram 内置代理支持 SOCKS5 和 MTProto；本脚本只通过 sing-box 提供兼容的 SOCKS5，不会把它称作 MTProto。

## 管理菜单

```
========== sing-box 多协议管理 ==========
Telegram: https://t.me/tuiji_channel
1) 添加单个本机入站（默认 VLESS + Reality 入站，可切换其他协议）
2) 添加 Hysteria2
3) 添加 TUIC
4) 添加 AnyTLS
5) 添加 Shadowsocks
6) 添加 Telegram SOCKS5（不支持 MTProto）
7) 查看节点
8) 查看节点参数/分享链接
9) 删除节点
10) 校验配置
11) 重启服务
12) 查看状态/监听端口
13) 查看日志
14) 防火墙检查说明
15) 修改服务器地址（重新生成分享链接）
16) 更新脚本
17) 中转 / 端口转发
18) 修改节点 TLS 指纹（多指纹分享链接）
19) 修改节点端口
20) 添加本机 VLESS + TLS 入站（域名连接；Xray；默认 XHTTP auto）
21) 批量添加全部 8 类节点并输出 v2rayNG / NekoBox 两组 Base64
22) 启用 TCP BBR 与内核网络优化（写入 /etc/sysctl.d/99-custom.conf，并可选择为已有节点开启 TCP Fast Open）
23) 查看管理脚本/节点数据/备份/日志占用
24) 节点服务保活/看门狗（启用/状态/检查/停用）
25) 查看 sing-box 入/出累计流量
26) 添加 VMess AEAD（TCP；alterId=0）
27) 添加 Trojan（TLS + 密码）
28) 添加 Argo 节点（Cloudflare Tunnel + VMess/VLESS WS）
29) Reality SNI 扫描（按地区/分类/自定义列表验证 TLS1.3、X25519、证书与 HTTP/2）
30) Telegram 机器人（配置 / 测试 / 推送 / 启停 / 日志）
31) 推送节点分享链接到 Telegram（全部或单个）
32) 修改 Reality 节点 SNI（握手域名）
33) 修改节点名称（自定义别名）
34) 多路复用（Multiplex）/ TCP Fast Open 开关（VMess、VLESS 无 Vision、Trojan、Shadowsocks）
35) 添加 VLESS + TLS（标准 TCP + TLS，不带 Vision；支持多路复用；非 Xray）
36) 导入 Clash / mihomo 配置或订阅（转换为 sing-box 出站）
0) 退出
```

菜单 **1** 会先让你选择要添加的本机入站协议；直接回车默认创建 VLESS + Reality + Vision，也可选择 Hysteria2、TUIC、AnyTLS、Shadowsocks、Telegram SOCKS5、VLESS + TLS（Xray）、VMess AEAD、Trojan、Argo 或 VLESS + TLS（sing-box，支持多路复用）。菜单 **2–6**、**20**、**26–28**、**35** 仍可直接添加对应协议。原有菜单项和编号保持不变，新增项一律顺延放在最后（32–36）。菜单 **36** 导入 Clash / mihomo 配置或订阅，见“导入 Clash / mihomo 配置”。VMess 以 TCP 直连本机公网地址，使用 `alterId=0`，并生成标准 `vmess://` 链接。VLESS + Reality 入站的服务器地址自动识别或按需填写，UUID、Reality 密钥和 short ID 在本机生成，SNI 与客户端指纹可配置。示例链接里的 `packetEncoding=xudp` 是客户端 VLESS 出站设置，不是服务端入站字段；sing-box 客户端默认使用 xudp，因此本机入站不需要单独配置它。

### sing-box 入站 / 出站累计流量

管理菜单选 **25**，或运行 `sb traffic`。首次使用会启用 sing-box [Clash API](https://sing-box.sagernet.org/configuration/experimental/clash-api/) 的 `/traffic` 统计接口，并安装一个 systemd / OpenRC 后台采集服务；API 只绑定 `127.0.0.1`，使用随机密钥，不会对公网开放。脚本把每秒增量保存到 `/etc/sing-box/manager/traffic-total.json`，因此累计值在 sing-box 重启或服务器重启后仍保留。统计从首次启用时开始，无法补算此前的流量；采集服务/API 中断期间的流量也无法补算。“入站 / 客户端上传（up）”和“出站 / 客户端下载（down）”分别显示，Xray sidecar 的流量不计入。运行 `sb traffic disable` 可停止采集并移除本功能添加的 API 配置，历史累计文件会保留。

### 添加节点的流程

- 在菜单 **1** 中选择入站协议（1–6、8、9、11 为 sing-box 协议，7 为 Xray VLESS + TLS），并设置端口；脚本会检查端口是否已被占用。VMess 使用 TCP、`alterId=0`，默认端口为 `10086`；VLESS + TLS（sing-box）默认端口 `443`，可用 `--mux` 直接开多路复用；Telegram SOCKS5 名称会自动从本地 sing-box 入站 tag 生成；没有合适 tag 时回退到服务器地址/主机名，并可选自定义名称（直接回车使用自动名称）。其他协议仍按提示输入名称。
- 第一次添加节点时，脚本会**自动识别服务器公网 IP**（依次尝试多个 IPv4 查询服务，失败再试 IPv6，最后看本机网卡），并显示为默认值：直接回车就用这个 IP，也可以输入你的域名。地址会保存下来，之后不再询问。
- 本机 Xray VLESS + TLS 入站必须输入有效域名；生成的客户端连接地址、TLS/SNI 和证书都会使用它。请先把域名解析到这台服务器。
- Reality 和 AnyTLS 会让你选择客户端 TLS 指纹，可以选多个或 `all`，直接回车就是 `chrome`（见下文“TLS 指纹”）。
- Reality 需要填写 SNI / 握手域名，可以直接输入，也可以选 2（按本机出口地区扫描）、3（按分类扫描）或 4（自定义列表扫描），脚本会在本机逐个验证 TLS 1.3 / X25519 / 证书 / HTTP/2 后列出可用项（见“Reality SNI 扫描”）；Hysteria2、TUIC、AnyTLS、Trojan 需要填写证书使用的域名或 IP（默认就是上一步的服务器地址），并可选择自签证书或使用已有证书；Shadowsocks 需要选择加密方式；Argo 需要选择快速隧道或命名隧道。
- Telegram SOCKS5 会生成随机用户名和密码，并输出 Telegram 官方 `https://t.me/socks?...` 与 `tg://socks?...` 一键添加链接，同时保留手动参数。
- 脚本先备份当前配置，再写入新节点并用 `sing-box check` 校验。校验失败会自动恢复最近一次备份；通过则重启服务。
- 屏幕上会显示节点参数、分享链接或手动配置字段，参数同时保存在 `/etc/sing-box/manager/<节点名>.json`。之后随时可以用菜单 8 或 `sb links` 再看。

### 批量添加全部协议节点

管理菜单选 **21**，或运行 `sb add-all`，可以按顺序新增本脚本支持的全部 8 类节点：VLESS + Reality、VMess AEAD/TCP、Hysteria2、TUIC、AnyTLS、Shadowsocks、Telegram SOCKS5，以及 Xray VLESS + TLS（默认 XHTTP auto）。开始前会要求输入 `y` 确认；随后沿用各协议原有的添加流程，逐项询问需要的名称、端口、TLS 域名或传输参数，并在每个节点创建成功后立即显示它的分享链接。第一次创建 Xray 节点时会额外安装独立的 Xray sidecar。

八类节点全部创建成功后，脚本会输出两条按客户端分组的 Base64 内容，解码后每行是一条分享链接：

- **v2rayNG**：VLESS + Reality、VMess、Shadowsocks。
- **NekoBox / sing-box**：VLESS + Reality、VMess、Hysteria2、TUIC、AnyTLS、Shadowsocks。Reality、VMess 和 Shadowsocks 会同时出现在两组中。

Telegram SOCKS5 不进入任何一组。Xray VLESS + TLS/XHTTP 也暂不放入两组：NekoBox 官方项目仍未提供稳定的 XHTTP 支持；v2rayNG 虽使用 Xray core，但它的分享链接导入不支持本脚本用于自签证书校验的 `pcs` pin，不能安全地直接导入该节点。脚本不会把它改成跳过证书验证的链接。

Hysteria2 只放进 NekoBox / sing-box 组；本脚本用自签证书，因此链接带 `insecure=1`。sing-box 将 `insecure` 定义为接受任意服务器证书，请妥善保管节点凭据，并了解这会降低证书校验强度。两条 Base64 都只是终端显示的文本，不是公网 URL，也不会部署订阅服务。

兼容性依据：[v2rayNG 官方仓库](https://github.com/2dust/v2rayNG)说明其使用 Xray / v2fly core；[Xray 出站协议列表](https://xtls.github.io/en/config/outbound.html)未列出 Hysteria2、TUIC 或 AnyTLS；v2rayNG 的 [`pinSHA256` 支持请求](https://github.com/2dust/v2rayNG/issues/4148)已被维护者标记为“不计划”。[NekoBox 官方协议列表](https://github.com/MatsuriDayo/NekoBoxForAndroid)包含 Hysteria2、TUIC 和 AnyTLS，而其 [XHTTP 支持请求](https://github.com/MatsuriDayo/NekoBoxForAndroid/issues/1087)仍未解决；[sing-box TLS 文档](https://sing-box.sagernet.org/configuration/shared/tls/)说明 `insecure` 会接受任意证书。

每类节点分别保存和校验，不是一个整体事务：如果某一步失败，先前成功创建的节点会保留，后面的协议不会继续添加。脚本不会自动开放端口；请按每个节点显示的协议和端口，在系统防火墙及云安全组中放行。

### Telegram 内置代理（SOCKS5）

添加节点：

```bash
sb tg
```

默认无需手动填写节点名称：管理器优先读取本机现有 sing-box 入站 tag，自动生成唯一的 Telegram 节点名；没有可用 tag 时，会用服务器地址或主机名生成，并提供可选的自定义输入，直接回车即可使用自动名称。自动名称重合时会递增。Telegram 手机端通常在“设置 → 数据和存储 → 代理设置 → 添加代理 → SOCKS5”中填写管理器显示的服务器地址、端口、用户名和密码；不同 Telegram 客户端的菜单位置可能略有区别。请在防火墙和云安全组中放行该节点的 TCP 端口（默认 `1080/tcp`）。脚本不会自动开放端口。

添加节点后，终端会显示 `https://t.me/socks?...` 和 `tg://socks?...` 两种官方 SOCKS5 深链。之后运行 `sb links`，找到 Telegram SOCKS5 节点，点击 HTTPS 链接或复制到 Telegram 打开并确认添加；也可以使用 `tg://` 应用深链，或按下方字段手动填写。若终端没有自动识别为可点击链接，直接复制整行即可。

两种一键链接都包含服务器地址和登录凭据；请像密码一样保管，不要公开粘贴或转发给不信任的人。参数已按 URL 编码，Telegram 打开链接后会自动解析。

此功能是 sing-box 的 SOCKS5 服务端，不是 Telegram 的 MTProto 代理；若你需要 MTProto，本脚本当前无法创建该类型节点。SOCKS5 凭据可使用于其他支持 SOCKS5 的客户端，也应按敏感信息保管。

### 服务器地址

查看所有节点的分享链接：

```bash
sb links
```

换了 IP、想改用域名、或者分享链接里的地址不对时，运行下面这条命令。它会重新识别公网 IP（回车确认，或输入域名），然后用新地址重新生成所有节点的分享链接：

```bash
sb host
```

IPv6 地址会自动在链接里加上方括号，例如 `vless://...@[2001:db8::1]:443`。

## 非交互命令（脚本化部署）

每个添加流程都有对应的命令行写法，加上 `-y` 就不会再问任何问题，没给的参数一律用默认值（节点名、端口、自签证书、自签名 SNI 等都是自动生成/自动选择）。

```bash
sb add reality --port 443 --sni auto -y
sb add trojan --domain vps.example.com --self-signed -y
sb add hy2 --port 8443 -y
sb add tuic --port 9443 -y
sb add anytls --port 10443 --fps chrome,firefox -y
sb add ss --port 11443 --method aes-256-gcm -y
sb add vmess --port 10086 -y
sb add vless --port 443 --mux --domain vps.example.com -y
sb add argo --proto vmess --quick -y
sb add argo --proto vless --token <TOKEN> --domain argo.example.com -y
sb install -y
```

`sb add <协议>` 的协议名可以用 `reality`、`vless`、`hy2`、`tuic`、`anytls`、`trojan`、`ss`、`vmess`、`argo`，也支持 `tg` 和 `xray`。`sb add` 不带协议时会打开原来的选择列表。注意 `vless` 是菜单 35 的 sing-box VLESS + TLS；Xray 的 VLESS + TLS 仍是 `xray` / `vless-tls`（保持旧用法不变）。

| 选项 | 作用 |
| --- | --- |
| `-y` / `--yes` / `--non-interactive` | 完全不提问，未给的参数用默认值 |
| `--tag` / `--name 名称` | 节点名（默认自动生成，如 `reality-1`） |
| `--port 端口` | 端口（默认自动选一个空闲端口） |
| `--sni 域名` / `--sni auto` | Reality 的 SNI；`auto` 先按 VPS 所在机房 / 云厂商选同网络最快的域名，失败再按出口地区扫描；`-y` 且不给 `--sni` 时也按机房自动选，全部失败才用 `www.bing.com` |
| `--provider aws` / `SB_SNI_PROVIDER=aws` | 跳过 IP 识别，直接按指定厂商选 SNI（aws / gcp / azure / oracle / cloudflare / alibaba / tencent / vultr / digitalocean / linode / hetzner / ovh / none） |
| `SB_REALITY_SNI=域名` / `SB_SNI_AUTO=0` | 环境变量：手动指定 Reality SNI（`--sni` 优先）/ 关闭按机房自动选择（`-y` 回到固定 `www.bing.com`） |
| `--up-mbps N` / `--down-mbps N` | Hysteria2 服务端带宽上限（Mbps），只在你给出时写入；不给时默认 `ignore_client_bandwidth`（客户端统一用 BBR） |
| `--client-bandwidth` | Hysteria2 保持旧行为：尊重客户端自己声明的带宽（Brutal 拥塞控制） |
| `--no-bbr` | `install` 时不自动应用 BBR / sysctl 调优 |
| `--fps chrome,firefox` / `--fps all` | 客户端 TLS 指纹（Reality / AnyTLS） |
| `--method aes-256-gcm` | Shadowsocks 加密方式 |
| `--domain 域名` / `--tls-host` / `--sni` | TLS 协议的证书域名/IP（Trojan、VLESS + TLS、Hysteria2、TUIC、AnyTLS）或 Argo 命名隧道的公网域名；Reality 节点的 `--sni` 仍是握手域名 |
| `--self-signed` | 显式指定用自签证书（默认行为） |
| `--cert cert.pem --key privkey.pem` | 用已有证书（例如 acme.sh / Let's Encrypt），此时分享链接不带 `insecure` |
| `--proto vmess` / `--proto vless` | Argo 节点本机入站用哪种 WebSocket 协议 |
| `--quick` / `--token <TOKEN>` | Argo 快速隧道 / 命名隧道 |
| `--path /argo-xxx` | Argo 的 WebSocket 路径 |
| `--tg-push` | 这个节点创建后直接把分享链接推送到 Telegram（需先 `sb tg config`） |
| `--region JP` / `--category dev` / `--list a.com,b.com` / `--file 列表.txt` | SNI 扫描的候选来源 |
| `--auto` | SNI 扫描后直接输出最快的域名 |
| `--parallel 1-32` | SNI 扫描并发数（默认 6） |

不加 `-y` 而直接给几个参数也可以（例如 `sb add trojan --port 2087`），只会在真正缺值的环节提问。

## Reality SNI 扫描

Reality 的 SNI / 握手域名是一个“伪装目标”，它需要支持 TLS 1.3、X25519 密钥交换、HTTP/2，并持有有效证书；否则客户端握手失败或特征不对。菜单 **29** 或 `sb scan-sni` 可以扫描并逐个验证候选域名。

```bash
sb scan-sni                       # 按本机出口地区选候选并验证
sb scan-sni --region JP           # 指定地区（US/JP/SG/HK/KR/DE/GB/FR/NL/TW/CA/AU/RU/IN/BR 等）
sb scan-sni --category dev        # 按分类：big-tech / cdn / dev / media / ecom / all
sb scan-sni --list "www.bing.com,github.com"
sb scan-sni --file ~/sni.txt      # 一行一个域名，支持逗号/空格分隔
sb scan-sni --region JP --auto    # 只输出最快的一个，便于脚本使用
sb scan-sni --dc                  # 按 VPS 所在机房 / 云厂商选同网络候选并实测（--provider aws 可强制厂商）
```

三种模式：

- **按 VPS 出口地区**：先用 `api.country.is`、`ipinfo.io`、`ifconfig.co` 等识别本机出口 IP 的国家代码，再用该地区的候选列表（含当地常见站点）+ 通用大厂/CDN/开发类域名。识别失败时用通用列表，也可以用 `--region` 手动指定。
- **按分类**：`big-tech`（大厂/CDN）、`cdn`、`dev`（开发/代码托管）、`media`（流媒体）、`ecom`（电商/区域站点）。
- **自定义列表**：`--list` 直接给域名，`--file` 读文件。

验证方式是**在你这台 VPS 上**对每个域名做一次真实握手：

```bash
openssl s_client -connect 域名:443 -servername 域名 -tls1_3 -groups X25519 -alpn h2 \
  -showcerts -verify_hostname 域名 -CAfile <系统 CA 包>
```

判定条件：协商结果为 `TLSv1.3`、只协商 X25519 时握手成功（TLS 1.3 下 `s_client` 不再打印 `Server Temp Key`，所以用 `-groups X25519` 强制验证）、ALPN 为 `h2`、证书链校验返回 `0 (ok)` 且域名匹配（`-verify_hostname`），并额外检查证书是否将在 30 天内过期。表格按握手延迟排序，标出 PASS/FAIL 和未通过的原因（无 HTTP/2、无 X25519、证书已过期、握手失败等），结果同时存到 `/etc/sing-box/manager/sni-scan.json`。

### 按机房 / 云厂商自动选择 SNI

Reality 服务端每处理一个新连接都要和 SNI 目标站握手，目标站和 VPS 在同一个云网络里时握手最快。添加 Reality 节点时（`-y`、`--sni auto`、交互菜单选项 5，或交互时同意“自动选择”）脚本会：

1. 用公网 IP 查 ASN / 机构名识别厂商：先 `ip-api.com`（as / org / isp / hosting），失败用 `ipinfo.io/org`，再失败就当作“未识别”；超时都很短，curl / wget 任一即可，不影响安装。
2. 按厂商取同网络候选：

| 厂商（ASN 举例） | 候选 SNI（按顺序） |
| --- | --- |
| AWS（AS16509 / AS14618） | d1.awsstatic.com、a0.awsstatic.com、aws.amazon.com、www.amazon.com |
| Google Cloud（AS15169 / AS396982） | www.google.com、cloud.google.com、www.android.com、developers.google.com、www.youtube.com |
| Microsoft Azure（AS8075） | www.bing.com、www.msn.com、www.linkedin.com |
| Oracle Cloud（AS31898） | docs.oracle.com、cloud.oracle.com |
| Cloudflare（AS13335） | www.cloudflare.com、developers.cloudflare.com、cdnjs.cloudflare.com、one.one.one.one |
| 阿里云（AS45102 / AS37963） | www.alibabacloud.com、www.aliexpress.com、www.alibaba.com |
| 腾讯云（AS132203 / AS45090） | www.tencentcloud.com、cloud.tencent.com |
| Vultr（AS20473） | docs.vultr.com、blogs.vultr.com |
| DigitalOcean（AS14061） | www.digitalocean.com、docs.digitalocean.com |
| Linode / Akamai（AS63949） | www.apple.com、www.icloud.com（Akamai 边缘） |
| Hetzner（AS24940） | www.hetzner.com、docs.hetzner.com |
| OVHcloud（AS16276） | 自家站点不支持 TLS 1.3，直接用通用列表 |
| 未识别 / 非云机房，或同网络候选都不可用 | addons.mozilla.org、www.mozilla.org、www.bing.com、www.apple.com、www.icloud.com、www.cloudflare.com |

3. 在本机用 `curl -w`（不加 `-L`）逐个实测：必须 TLS 1.3、HTTP/2、首页状态码正好 200 且不跳转（3xx 一律淘汰）；有 openssl 时再复核 X25519 和证书。按 TLS 握手耗时（`time_appconnect - time_connect`）排序，相同再比总耗时；打印每个候选的 TLS 握手、总耗时、状态码和最终选中的域名。
4. 全部不通过时回退到原有逻辑：`--sni auto` 走按出口地区扫描，`-y` 用 `www.bing.com`。

添加 Reality 节点时，SNI 的选项里也可以直接选扫描模式；完全非交互时用 `--sni auto`。交互添加时如果 SNI 保持默认 `www.bing.com`，脚本会询问是否按出口地区扫描并改用握手最快的已验证域名（回车即扫描，输入 n 保持 `www.bing.com`）；`-y` 不会扫描。扫描结果只代表**这台 VPS** 到该域名的网络与 TLS 能力：客户端所在网络是否同样可访问该域名，需要你自己判断；候选列表也不是“不会被阻断”的保证，请按实际线路挑选。

## Trojan 节点与自签证书

菜单 **27**，或 `sb trojan` / `sb add trojan`。Trojan 入站是 TLS + 密码（TCP），因此必须有证书。

- 默认给每个节点生成独立的 RSA 2048 自签证书，存放在 `/etc/sing-box/certs/<节点名>.crt` 和 `.key`（私钥 600，证书 644，CN 和 SAN 都写成节点域名/IP，有效期 825 天）。这样多个节点用不同域名时不会互相串证书。
- 想用 Let's Encrypt / acme.sh 的证书：加 `--cert /path/fullchain.pem --key /path/privkey.pem`（交互模式下选“2) 已有证书文件”）。此时分享链接**不带** `insecure`，客户端会正常校验证书，所以域名必须和证书匹配、并解析到这台机器。
- 自签时 Hysteria2、TUIC、AnyTLS、Trojan 的分享链接会分别带 `insecure=1` / `allow_insecure=1` / `allowInsecure=1`，`sni` 也一并写入；换成受信任证书后这些参数会自动去掉。
- 老版本创建的节点（共用 `server.crt`）不受影响，配置里仍然指向原路径；新节点不再新建共享证书。

## Argo（Cloudflare Tunnel）节点

菜单 **28**，或 `sb argo add` / `sb add argo`。脚本会：

1. 从 Cloudflare 官方 GitHub Releases 下载对应架构的 `cloudflared` 到 `/usr/local/bin/cloudflared`（已存在且能运行时直接复用，不会覆盖其他程序）。
2. 在本机建一个**只监听 `127.0.0.1`** 的 WebSocket 入站（默认 VMess，也可 `--proto vless`），路径随机生成（如 `/argo-a1b2c3`）。
3. 把 `cloudflared` 装成 systemd / OpenRC 服务 `cloudflared-<节点名>`，开机自启、自动重启。
4. 生成 VMess（`net=ws`、`tls=tls`、`host`/`sni` 为隧道域名）或 VLESS WS 分享链接，端口 443。

两种隧道：

- **快速隧道（`--quick`）**：走 `trycloudflare.com` 临时域名，不需要 Cloudflare 账号，也没有可用性保证。**域名会在 cloudflared 重启后变化**，变了以后运行 `sb argo url <节点名>` 重新读取并刷新分享链接。
- **命名隧道（`--token <TOKEN> --domain <域名>`）**：在 Cloudflare Zero Trust → Networks → Tunnels 创建隧道，复制 Token，并在该隧道的 Public Hostname 里把域名指向 `http://127.0.0.1:<本机端口>`（路径用脚本显示的 `/argo-xxxx`）。域名固定，适合长期使用。Token 保存在 `/etc/sing-box/manager/argo/<节点名>.token`（600），不会出现在进程参数里。

常用命令：

```bash
sb argo list                 # 列出 Argo 节点、域名和分享链接
sb argo url argo-1           # 快速隧道换域名后刷新
sb argo log argo-1           # 查看 cloudflared 日志
sb argo remove argo-1        # 删除节点、服务、Token 和记录
```

Argo 节点的本机端口不需要对公网放行；只有 `cloudflared` 需要能出站访问 Cloudflare（TCP/UDP 443）。脚本不修改防火墙。

## TLS 指纹（多指纹分享链接）

VLESS + Reality 和 AnyTLS 节点可以设置一个或多个客户端 TLS 指纹（uTLS `fp`），每个指纹生成一条分享链接，名称是 `节点名-指纹`，例如 `reality-1-chrome`、`reality-1-firefox`。只选一个指纹时，链接名称就是节点名本身。

可选的指纹：`chrome`、`firefox`、`safari`、`ios`、`android`、`edge`、`360`、`qq`、`random`、`randomized`（每次连接随机）。

- **Reality 不支持 `android` 和 `360`**：这两个指纹没有 Reality 需要的 TLS 1.3 X25519 密钥交换，客户端会连不上（sing-box 报 `nil ecdheKey`）。选了也会被自动跳过，`all` 对 Reality 是可用的 8 种。
- **AnyTLS** 10 种都可以用。
- **Hysteria2、TUIC、Shadowsocks** 不使用 uTLS 指纹（前两个走 QUIC，Shadowsocks 没有 TLS），无需设置。

添加节点时会直接让你选。已有的节点随时可以修改，**只改分享链接，UUID、密钥、端口和服务端配置都不变**，正在使用的客户端不受影响。

查看所有节点的指纹并选择要修改的节点：

```bash
sb fp
```

打开某个节点的指纹菜单（添加 / 删除 / 重新选择）：

```bash
sb fp reality-1
```

直接把一个节点设成几个指纹（覆盖原来的列表）：

```bash
sb fp reality-1 chrome,firefox,safari,ios
```

一个节点输出所有可用指纹的链接：

```bash
sb fp reality-1 all
```

改完后查看每个指纹的分享链接：

```bash
sb links
```

老节点没有设置过指纹时：Reality 链接按 `chrome` 显示（和以前一样），AnyTLS 链接不带 `fp`。

## 修改节点端口

已有节点可以直接换端口，**UUID、密钥、密码和指纹都不变**，只是端口变了。中转入口和端口转发也可以这样改。

查看节点后按提示选择节点和新端口（直接回车使用推荐的空闲端口）：

```bash
sb port
```

直接把一个节点改到指定端口，例如把 `reality-1` 改成 `2443`：

```bash
sb port reality-1 2443
```

改完后查看新的分享链接：

```bash
sb links
```

脚本会自动做这些事：

- 检查新端口是 1-65535 的数字，没有被本脚本的其他节点、中转、端口转发占用，也没有被其他程序占用。按协议检查对应的端口类型：Reality / AnyTLS 查 TCP，Hysteria2 / TUIC 查 UDP，Shadowsocks 查 TCP 和 UDP。
- 先备份配置，用 `sing-box check` 校验，再重启 sing-box，并确认 sing-box 真的在新端口上监听。任何一步失败都会恢复原配置，节点继续用原来的端口。
- 改完后输出新的分享链接（多指纹节点每个指纹一条），并提醒放行新端口（TCP 或 UDP）。
- 如果本机有端口转发或中转指向这个节点的旧端口，会一起改成新端口。

改完端口后还需要你自己做：

- 在防火墙和云服务商的安全组里放行新端口，例如 `ufw allow 2443/tcp`（Hysteria2 / TUIC 用 `/udp`）。旧端口可以关闭。
- 正在使用的客户端重新导入新链接，或者把客户端里的端口改成新端口。
- 如果**其他服务器**上有中转或端口转发把这个节点当作落地，脚本无法知道，需要在那台机器上删除旧中转，再用新链接重新添加。

## 中转和端口转发

在**中转机**（客户端连接的那台 VPS）上运行本脚本。落地机可以是任何 sing-box / Xray 节点，也可以是另一台装了本脚本的服务器。打开中转菜单：

```bash
sb relay
```

```
========== 中转 / 端口转发 ==========
1) 添加中转（客户端用本脚本的协议连本机，流量转到落地节点）
2) 添加端口转发（TCP/UDP 原样转发到目标地址:端口）
3) 查看中转/转发和分享链接
4) 删除中转/转发
0) 返回
```

### 中转：客户端 → 中转机 → 落地机

中转机上新建一个入口节点，这个入口收到的流量全部从落地节点出去；**其他节点不受影响，仍然从中转机直连**。

```bash
sb relay add
```

操作流程：

- **粘贴落地节点的分享链接**。支持 `vless://`（Reality / TLS / 无加密，tcp / ws / grpc / http / httpupgrade）、`vmess://`（TCP，或 Argo / CDN 那种 WebSocket + TLS）、`trojan://`（tcp / ws / grpc）、`hysteria2://` 或 `hy2://`、`tuic://`、`anytls://`、`ss://`，本脚本生成的链接都能直接用。在落地机上运行 `sb links` 就能看到它的链接。
- 没有链接时直接回车，改为**手动填写**：选择落地协议（新增 Trojan 和 VMess + WS/TLS），再填地址、端口、UUID / 密码等。
- 落地是 TCP 协议（VLESS、VMess、Trojan、AnyTLS、Shadowsocks）时，脚本会测试从中转机能不能连上落地端口，连不上只提示，不会阻止添加。
- 选择**中转入口协议**（客户端连接中转机用的协议，1-8：VLESS Reality、Hysteria2、TUIC、AnyTLS、Shadowsocks、Trojan、VMess TCP、Argo，和添加普通节点一样），填写名称和端口。名称默认是 `relay-reality-1`、`relay-hy2-1` 这样的格式。
- **所有节点类型都能当入口，也都能当落地**：入口就是普通节点（含 Trojan、VMess、Argo），落地就是普通出站（含 Trojan、VMess WS+TLS）。
- 脚本先备份配置，再添加入口、落地出站和只针对这个入口的路由规则，用 `sing-box check` 校验，失败自动恢复。
- 屏幕上会显示**给客户端用的分享链接**，地址是中转机的公网 IP。客户端导入这个链接即可。

### 端口转发：中转机端口 → 目标地址:端口

把中转机某个端口收到的 TCP / UDP 流量原样转发到目标，不解密，适合转发任意节点或服务。

```bash
sb relay forward
```

- 目标可以填 `地址:端口`（例如 `1.2.3.4:443`，IPv6 写成 `[2001:db8::1]:443`），也可以**直接粘贴落地节点的分享链接**。
- 选择转发协议 `tcp`、`udp` 或 `both`。粘贴链接时会自动给出默认值：Hysteria2 / TUIC 用 `udp`，VLESS / AnyTLS / Trojan 用 `tcp`，Shadowsocks 用 `both`。
- 本机监听端口默认和目标端口相同（被占用时自动换一个空闲端口）。
- 粘贴的是分享链接时，脚本会生成**换成中转机地址和端口的新链接**，客户端直接导入；填的是 `地址:端口` 时，客户端使用落地节点原来的配置，只把地址和端口改成中转机的。

### 查看和删除

查看所有中转、转发以及客户端分享链接：

```bash
sb relay list
```

删除一个中转或转发（会同时删除它的入口、落地出站和路由规则，不影响其他节点）：

```bash
sb relay del relay-reality-1
```

不带名称时会先列出所有中转/转发，再让你输入名称：

```bash
sb relay del
```

记得在中转机的防火墙放行入口端口：中转按入口协议放行（见“防火墙”），端口转发按添加时选择的 `tcp` / `udp` / `both` 放行。落地机上对应的端口也要允许中转机访问。

## 导入 Clash / mihomo 配置（转换为 sing-box 出站）

把 Clash / mihomo 的配置文件或订阅里的节点转换成 sing-box 出站：每个节点按节点名命名（重名自动加 `-2`、`-3`），再加上一个 selector **`proxy`**（默认选 `auto`）和一个 urltest **`auto`**（每 5 分钟测一次延迟，自动选最快的节点）。

```bash
sb import-clash /root/clash.yaml
```

```bash
sb import-clash 'https://example.com/api/v1/client/subscribe?token=xxx'
```

也可以在菜单里选 **36**，按提示输入文件路径或订阅地址。

**支持的来源**

- Clash / mihomo 完整配置或订阅（YAML，读取其中的 `proxies`；`proxy-groups`、`rules` 不转换）。下载订阅时使用 `clash.meta` 的 User-Agent，订阅服务会返回 Clash 格式。
- 如果内容不是 YAML，再按 Base64 或纯文本的分享链接列表解析（`vless://`、`vmess://`、`trojan://`、`hysteria2://`、`tuic://`、`anytls://`、`ss://`，与中转的落地链接解析相同）。
- 配置里的 `proxy-providers` 不会自动下载，需要的话把它们的地址单独导入。

**两种导入方式**

- **合并到本机配置（默认）**：只在 `/etc/sing-box/config.json` 里新增节点出站、`proxy` 和 `auto`；入站、原有出站和原有路由都不动，`route.final` 仍是原来的出口（通常是 `direct`），所以默认**不会**改变现有节点的流量走向。想让某个本机入站的流量改走导入的节点（相当于把它变成中转入口），加 `--route 入站名称`：

  ```bash
  sb import-clash /root/clash.yaml --route reality-1
  ```

  写入前会备份到 `/var/backups/sing-box-manager/`，写入后用 `sing-box check` 校验并重启服务，校验或启动失败会自动恢复原配置。再次导入会**替换**上一次导入的全部节点（记录在 `/etc/sing-box/manager/clash-import.json`），不会越积越多。如果本机配置里已经有不是本功能创建的 `proxy` 或 `auto` 出站，脚本会停下，不会覆盖。

  ```bash
  sb import-clash status
  ```

  ```bash
  sb import-clash clear
  ```

  `status` 查看上次导入的来源和节点，`clear` 删除上次导入的全部节点、分组和 `--route` 规则。

- **生成独立客户端配置**：加 `--output 文件`，生成一份完整的 sing-box 客户端配置（本地 `127.0.0.1:2080` HTTP / SOCKS5 混合端口，默认走 `proxy` → `auto`），**不改本机服务配置**。目标文件已存在时先备份为 `文件.bak-时间`；没通过 `sing-box check` 就不写入。端口可用 `--listen-port` 修改：

  ```bash
  sb import-clash /root/clash.yaml --output /root/sing-box-client.json --listen-port 7890
  ```

**转换范围**

| Clash 类型 | 转换为 | 说明 |
| --- | --- | --- |
| `ss` | `shadowsocks` | 含 2022 加密（`2022-blake3-*`）、`udp-over-tcp`；插件 `obfs`（http / tls）→ `obfs-local`，`v2ray-plugin`（仅 websocket）→ `v2ray-plugin`，`shadow-tls` → 额外生成一个 `shadowtls` 辅助出站（`节点名-shadowtls`，不进分组）。`restls`、`kcptun` 等插件跳过 |
| `vmess` | `vmess` | TCP / WS / gRPC / H2 / HTTP、TLS、`packet-encoding`、`global-padding`、`authenticated-length` |
| `vless` | `vless` | TLS 与 Reality（`reality-opts` → `public_key` / `short_id`，自动开启 uTLS）、`flow: xtls-rprx-vision`、WS / gRPC / H2 / HTTP / HTTPUpgrade（`v2ray-http-upgrade`）。**XHTTP 跳过**（sing-box 不支持）；`encryption` 非 `none` 的跳过 |
| `trojan` | `trojan` | TCP / WS / gRPC；trojan-go 的 `ss-opts` 跳过 |
| `hysteria2` | `hysteria2` | `obfs: salamander`、端口跳跃 `ports: 443,20000-30000` → `server_ports`、`hop-interval`、`up` / `down`（支持 `50 Mbps`、`1 Gbps` 写法） |
| `hysteria` | `hysteria` | Hysteria v1，只支持 `protocol: udp` |
| `tuic` | `tuic` | 只支持 TUIC v5；带 `token` 的 v4 节点跳过 |
| `anytls` | `anytls` | 含空闲会话参数 |
| `wireguard` | **endpoint** `wireguard` | 按 sing-box 1.11+ 的新格式写在 `endpoints` 里；`reserved` 支持数组、`"1,2,3"` 和 Base64 三种写法；支持 `peers` 多 peer；AmneziaWG 跳过 |
| `naive` | `naive` | 需要本机 sing-box 支持 naive 出站（官方 1.14.12 Linux 发布包实测支持，包里自带 `libcronet.so`）；不支持时该节点在预检时被跳过并给出 sing-box 的报错 |
| `socks5` | `socks` | 带 TLS 的 SOCKS5 跳过（sing-box 不支持） |
| `http` | `http` | 可带 TLS、自定义请求头 |
| `ssr`、`snell`、`mieru`、`ssh` 等 | — | 跳过并提示 |

通用字段：`tls` / `servername` / `sni` / `skip-cert-verify` / `alpn` / `client-fingerprint`（uTLS）/ `ech-opts`、`tfo`、`mptcp`、`smux`（→ `multiplex`，含 brutal）、`udp: false`（→ `network: tcp`）、`dialer-proxy`（→ `detour`，指向本次导入的同名节点）。证书指纹锁定 `fingerprint` 和自定义 CA 会被忽略并提示。WS 路径里的 `?ed=2048` 会转成 `max_early_data`。`network: http`（TCP + HTTP 伪装头）按 sing-box 的 HTTP 传输处理，与 Xray / V2Ray 服务端可能不兼容，会单独提示。

**单个节点出错不会中断导入**：每个节点转换后都会单独用 `sing-box check` 预检，转换失败或校验不通过的节点会列在“已跳过”里并写明原因，其余节点照常导入。

**YAML 解析工具**：依次使用已安装的 `yq`（mikefarah 版或 Python 版都可以）、`python3` + PyYAML；都没有时自动下载对应架构的 mikefarah/yq 到 `/usr/local/bin/singbox-yq`（不会覆盖系统里已有的 `yq`）。只导入分享链接列表时不需要 YAML 工具。

## Telegram 机器人（推送与远程管理）

机器人可以做两件事：把节点分享链接**主动推送到 Telegram**，以及常驻后台，让你在手机上用命令**查看节点、新建、删除、跑 SNI 扫描**。

### 1. 配置

1. 在 Telegram 找 [@BotFather](https://t.me/BotFather)，`/newbot` 建一个机器人，拿到形如 `123456789:AAF...` 的 Token。
2. 先给机器人发一条 `/start`（否则机器人不能主动给你发消息）。
3. 在服务器上配置：

```bash
sb tg config
```

它会依次问 Token、允许的 chat_id 和“新节点自动推送”；也可以一条命令写完：

```bash
sb tg config --token '123456789:AAF...' --chat-id '123456789' --auto-push
```

不知道自己的 chat_id：先给机器人发一条消息，再运行 `sb tg id`，它会把最近的 chat_id 列出来。配好后运行 `sb tg test`，应该能在 Telegram 里收到一条测试消息。

配置保存在 `/etc/sing-box/manager/tgbot.conf`（权限 600）。`TG_CHAT_ID` 支持用逗号分隔多个 id（例如自己 + 一个私有群）。

### 2. 推送分享链接

```bash
sb tg push               # 推送全部节点的分享链接
sb tg push reality-1     # 只推送一个节点
```

菜单 **31** 也是同一个动作。配置了 `--auto-push`（`TG_AUTO_PUSH=1`）后，**每次新建 sing-box 节点**（菜单、`sb add`、批量添加）都会自动把该节点的分享链接发到 Telegram；机器人里的 `/add` 会直接把链接回复在对话里，不重复推送。`sb tg config` 交互配置时可以随时开关。内容过长时自动分成多条消息，超过 12000 字符则改发 `.txt` 文件。

### 3. 常驻机器人与远程管理

```bash
sb tg enable      # 安装并启动 systemd / OpenRC 服务 sing-box-tgbot，开机自启
sb tg status      # 配置 + 服务状态
sb tg logs        # 最近日志
sb tg stop        # 只停止（保留服务文件）
sb tg disable     # 停止并移除服务文件与开机自启
```

机器人用长轮询（`getUpdates`）工作，不需要公网 IP、域名或开放端口。它**只接受 `TG_CHAT_ID` 里列出的会话**，其他 chat_id 发来命令只会收到一条“未授权”提示。

| 命令 | 作用 |
| --- | --- |
| `/start`、`/help` | 命令列表 |
| `/status` | sing-box 版本、服务状态、监听端口 |
| `/list` | 节点列表 |
| `/links [名称]`、`/push [名称]` | 全部（或指定节点）的分享链接 |
| `/add <协议> [--选项]` | 新建节点，例如 `/add trojan --port 2087`、`/add reality --sni auto`、`/add hy2`、`/add vless-tls --mux`（新协议在机器人里叫 `vless-tls`，`/add vless` 仍然是 Reality） |
| `/del 名称` | 删除节点 |
| `/scan [JP\|dev]` | Reality SNI 扫描（地区代码或分类） |
| `/argo list`、`/argo url 名称` | Argo 隧道节点 |
| `/id`、`/ping` | 当前 chat_id、连通性 |

注意：

- 机器人以 **root** 运行，命令等同于服务器上的 `sb`，只能在**自己的私聊或私有群**里用；不要把机器人拉进公开群。
- Token 等同于机器人的密码，配置文件是 600；机器人调用 Telegram API 时，Token 和消息内容都放在临时 curl 配置文件里，不出现在 `ps` 的进程参数中。
- 机器人的 `/add` 是非交互模式：没给的参数用默认值（自动选端口、自签证书等）。想指定就带上和 `sb add` 一样的选项。
- 用其他程序（比如一份手动运行的 `sb tg poll`）跑同一个机器人会抢 `getUpdates`，脚本会用 `$DATA/.tgbot.lock` 阻止重复启动，报 409 时应先 `sb tg stop`。

## 命令一览

| 命令 | 作用 |
| --- | --- |
| `sb` | 打开管理菜单 |
| `sb5` | 直接添加 Shadowsocks 节点；也可运行 `sb 5`、`sb ss` 或 `sb add-ss` |
| `sb tg` | 添加 Telegram SOCKS5 节点（不支持 MTProto，保持原来的用法） |
| `sb vmess` / `sb add-vmess` | 添加 VMess AEAD/TCP 直连节点（默认端口 `10086`） |
| `sb vless` / `sb add-vless` | 添加 VLESS + TLS（TCP，不带 Vision，可开多路复用）节点（默认端口 `443`） |
| `sb trojan` / `sb add-trojan` | 添加 Trojan 节点（TLS + 密码，默认端口 `20443`） |
| `sb add <协议> [--选项] -y` | 非交互添加节点：`reality`、`vless`、`hy2`、`tuic`、`anytls`、`trojan`、`ss`、`vmess`、`argo`、`tg`、`xray`；`--sni auto` 会先扫描再选最快的 SNI |
| `sb argo add` | 添加 Argo（Cloudflare Tunnel）节点，`--quick` 快速隧道或 `--token` 命名隧道 |
| `sb argo list` / `url 名称` | 列出 Argo 节点，或快速隧道换域名后刷新分享链接 |
| `sb argo log` / `remove 名称` | 查看 cloudflared 日志，或删除 Argo 节点及其服务 |
| `sb scan-sni [--region JP\|--category dev\|--list a.com,b.com\|--auto]` | Reality SNI 扫描，验证 TLS 1.3 / X25519 / 证书 / HTTP/2 并按延迟排序 |
| `sb tg config` | 配置 Telegram 机器人的 Token / chat_id / 自动推送 |
| `sb tg test` / `sb tg id` | 发送测试消息；读取给机器人发过消息的 chat_id |
| `sb tg push [名称]` | 推送全部（或指定节点）分享链接到 Telegram |
| `sb tg enable` / `start` / `stop` / `restart` | 安装并启停常驻机器人服务（systemd / OpenRC，服务名 `sing-box-tgbot`） |
| `sb tg status` / `logs` / `disable` | 机器人状态、日志，停用并移除服务文件 |
| `sb add-all` | 逐项新增全部 8 类节点，最后输出 v2rayNG 与 NekoBox/sing-box 两组 Base64 内容 |
| `sb bbr` | 把 27 项内核网络参数（BBR、fq、TCP Fast Open、tcp_slow_start_after_idle 等）写入 `/etc/sysctl.d/99-custom.conf` 并立即生效 |
| `sb bbr status` / `sb bbr reset` | 查看 BBR / 队列规则 / TCP Fast Open 状态，或恢复修改前的拥塞控制算法 |
| `sb bbr tfo [名称\|all]` | 列出或为已有节点打开入站 `tcp_fast_open`（只改这一项，不动 multiplex） |
| `sb mux` | 多路复用（Multiplex）/ TCP Fast Open 菜单 |
| `sb mux status` | 列出适用节点的 mux、padding、`tcp_fast_open` 状态 |
| `sb mux on [名称\|all]` | 为全部或指定节点启用 multiplex（h2mux，padding 关闭）并打开 `tcp_fast_open` |
| `sb mux off [名称\|all]` | 关闭 multiplex（`tcp_fast_open` 保留） |
| `sb mux padding on\|off` | 对已启用 mux 的节点统一打开/关闭 padding |
| `sb mux client 名称` | 输出该节点对应的 sing-box 客户端出站 JSON（带 multiplex / tcp_fast_open） |
| `sb storage` / `sb disk` | 统计管理器相关脚本、节点数据、备份和日志占用（只读） |
| `sb watchdog enable/status/check/disable` | 手动启用、查看、立即检查修复或停用节点服务看门狗 |
| `sb links` | 查看所有节点的参数和分享链接 |
| `sb host` | 修改服务器地址并重新生成分享链接 |
| `sb relay` | 中转 / 端口转发菜单 |
| `sb relay add` | 添加中转（本机入口 → 落地节点） |
| `sb relay forward` | 添加端口转发（TCP/UDP → 目标地址:端口） |
| `sb relay list` | 查看中转/转发和分享链接 |
| `sb relay del 名称` | 删除中转/转发 |
| `sb import-clash 文件\|URL` | 导入 Clash / mihomo 配置或订阅（也支持 Base64 分享链接列表），转成 sing-box 出站 + `proxy` / `auto` 分组，默认合并进本机配置（入站不动） |
| `sb import-clash … --route 入站名` | 导入后让这个入站的流量走 `proxy` |
| `sb import-clash … --output 文件` | 生成独立的 sing-box 客户端配置，不改本机配置（`--listen-port` 改本地端口，默认 `2080`） |
| `sb import-clash status` / `clear` | 查看 / 清除上次导入的节点 |
| `sb port` | 修改节点端口（按提示选择） |
| `sb port 名称 新端口` | 直接把节点改到新端口，UUID、密钥、密码、指纹都不变 |
| `sb xray add` | 添加 Xray VLESS + TLS 节点，默认 XHTTP auto |
| `sb xray status` / `sb xray log` | 查看 Xray sidecar 状态和日志 |
| `sb xray check` / `sb xray restart` | 校验或重启 Xray sidecar |
| `sb fp` | 查看并修改节点的 TLS 指纹 |
| `sb fp 名称 chrome,firefox` | 把节点设为这几个指纹，每个指纹一条分享链接（`all` 表示全部可用指纹） |
| `sb check` | 校验 sing-box 配置 |
| `sb status` | 查看 sing-box 版本、服务状态和监听端口 |
| `sb restart` | 重启 sing-box |
| `sb log` | 查看 sing-box 日志（默认最后 100 行，例如 `sb log 300`） |
| `sb firewall` | 查看防火墙放行说明 |
| `sb update` | 从本仓库下载最新版脚本并更新 `sb` |
| `sb shortcut` | 创建或刷新 `sb` 快捷命令及 `sb5`（不会覆盖已有的同名命令） |
| `sb remove-shortcut` | 删除本脚本创建的 `sb` 和 `sb5` 快捷命令（看门狗启用时需先停用） |
| `sb version` | 显示脚本版本 |
| `sb help` | 显示帮助 |

从早于 `2026.11.13.2` 的旧版升级后，运行一次 `sb shortcut` 即可创建 `sb5` 快捷入口；新安装和之后的更新会自动创建或维护它。

如果 `/usr/local/bin/sb` 已经被别的程序占用，脚本不会覆盖它，会提示你改用 `./singbox-manager.sh` 加上面的命令，例如 `./singbox-manager.sh links`。

## 服务器 TCP BBR

`install` 默认会自动执行一次（条件不满足时自动跳过，`--no-bbr` 关闭）；之后也可在管理菜单选 **22**，或运行 `sudo sb bbr`。这是服务器级 TCP 设置，不属于任何节点协议。内核需已注册标准 `bbr` 算法（Debian 9+ / Ubuntu 18.04+ / AlmaLinux 8+ 的默认内核都有）；若内核未注册，`sysctl` 会在该项报错。脚本会把 27 项参数写入 `/etc/sysctl.d/99-custom.conf` 并执行 `sysctl --system`，包括：

- 拥塞控制与队列：`net.ipv4.tcp_congestion_control=bbr`、`net.core.default_qdisc=fq`；
- 握手与延迟：`net.ipv4.tcp_fastopen=3`（客户端与服务端都启用）、`net.ipv4.tcp_slow_start_after_idle=0`（空闲后不重置拥塞窗口）；
- 连接接纳：`net.core.somaxconn=8192`、`net.ipv4.tcp_max_syn_backlog=8192`；
- 缓冲区：`tcp_rmem` / `tcp_wmem` 与 `rmem_max` / `wmem_max` 到 64 MiB，另有 `tcp_mtu_probing`、`tcp_sack`、`tcp_window_scaling`、`tcp_ecn=2`、`tcp_no_metrics_save`、`tcp_rfc1337` 等；
- 转发：IPv4 / IPv6 forwarding 与 `route_localnet`（中转、Argo、Xray 回环需要）。

该文件由脚本整体覆盖写入，请勿把其他自定义参数放在这个文件里。`sudo sb bbr status` 查看当前拥塞控制、队列规则和 TCP Fast Open 值；`sudo sb bbr reset` 确认后恢复原拥塞控制算法。BBR 对不同网络路径的收益并不相同，内核是否支持也不代表它在所有环境里都一定最快。

内核参数生效后，菜单 **22** 会接着列出已有入站节点，让你选择顺便打开入站的 `tcp_fast_open`（内核的 `net.ipv4.tcp_fastopen=3` 只是前提，入站自己不打开这一项不会真正生效）：

- 列表按编号给出每个节点的名称、协议、端口和当前开关状态；
- 可以输入单个编号、多选（如 `1 3` 或 `1,3`）、`all` 全选，或直接回车跳过（不改动任何节点）；
- 只写 `tcp_fast_open: true`，不碰 `multiplex` / `padding`，改完照旧跑 `sing-box check`，校验或重启失败会自动恢复原配置；
- 可开启的协议是 TCP 类入站：VLESS、VMess、Trojan、Shadowsocks、AnyTLS、SOCKS；**Hysteria2、TUIC 是 QUIC（UDP）协议，没有这个字段**，不会出现在列表里；
- 没有配置、没有 sing-box 程序或没有适用节点时只提示一句，不会报错退出；非交互调用（管道、脚本、`-y`）不会提问，行为与以前一致。

脚本化时用 `sudo sb bbr tfo`（只列状态）、`sudo sb bbr tfo all`（全部适用节点）或 `sudo sb bbr tfo 节点名`（单个节点）。服务器打开后，只有客户端也支持并启用 TCP Fast Open（如 sing-box 出站的 `tcp_fast_open`）才能实际用上；普通客户端的连接不受影响。

## 多路复用（Multiplex）与 TCP Fast Open

管理菜单选 **34**，或运行 `sudo sb mux`。sing-box 的多路复用把多条连接合并到少数长连接上，减少握手次数，对网页浏览、多标签页这类小请求密集的流量延迟更友好；代价是单条连接突发拥塞时可能互相影响。

适用范围（服务器端只会处理这些入站）：

| 协议 | 支持情况 |
| --- | --- |
| VMess、Trojan、Shadowsocks | 支持，推荐开启 |
| VLESS（不带 `xtls-rprx-vision`） | 支持。菜单 **35** 的 VLESS + TLS 节点不带 Vision，可直接开 mux；菜单 1 的 Reality 节点带 Vision，不在适用列表中 |
| VLESS + Reality + Vision | **不可加**：Vision 与 mux 互斥 |
| Hysteria2 / TUIC | **不需要**：QUIC 协议本身已多路复用 |
| AnyTLS | **不需要**：协议自带多路复用与 padding |
| Argo（WS + Cloudflare） | 默认不在适用列表中 |
| Xray sidecar | 走 Xray 自己的 mux，不用 sing-box mux |

行为：

- 新节点默认打开 `tcp_fast_open`（入站字段），但 **不默认开启 mux**，避免未预期的客户端不匹配。已有节点的 `tcp_fast_open` 可以在菜单 22 跑完内核优化后顺便选择打开，或单独运行 `sb bbr tfo`。
- `sb mux on all` 会为全部适用入站写入 `multiplex: {enabled: true, padding: false}` 并打开 `tcp_fast_open`，一次性 `commit_jq` 提交（校验失败会自动恢复原配置）。
- **服务器打开 mux 不会拒绝未开 mux 的普通连接**，只开 mux 的服务器对现有客户端保持兼容。
- 客户端必须用支持 **sing-box mux** 的客户端（NekoBox / sing-box 内核）并开启 mux，协议默认 `h2mux`；**Xray / v2rayNG 的 mux（mux.cool）与 sing-box mux 不兼容**，这类客户端请关闭自己的 mux，否则连不上。
- `padding` 默认关闭。服务器打开 padding 后，已开 mux 的客户端也必须打开 padding，否则会被拒绝；两端不一致的表现是能握手但很快断开。
- `sb mux client 名称` 直接打印该节点对应的 sing-box 客户端出站 JSON（含 `multiplex`、`tcp_fast_open`），粘进客户端 `outbounds` 即可，并保证 padding 与服务器一致。
- 添加节点时也可用 `--mux`（或 `--mux-padding`）一次性给新节点开启：`sb add trojan --mux -y`。

改完配置脚本会重新校验并重启 sing-box；`sb mux status` 可随时核对每个节点的 mux / padding / TCP Fast Open 状态。

## VLESS + TLS（sing-box，支持多路复用）

管理菜单选 **35**，或运行 `sb add vless` / `sb vless`。它创建的是标准 sing-box `type: "vless"` 入站：TCP + TLS，`users[].uuid` 里 **没有** `flow`，也就是不带 `xtls-rprx-vision`。正因为不带 Vision，这个节点可以开 sing-box 多路复用，与菜单 1 / `sb add reality` 的 Reality + Vision 节点互补：

- 入站字段：`tcp_fast_open: true`、`users: [{uuid}]`、`tls: {enabled: true, certificate_path, key_path}`，默认每个节点一份独立自签证书（可用 `--domain` / `--tls-host` / `--sni` 指定证书域名；也可用 `--cert` / `--key` 指已有证书）。
- 添加时可以顺手开 mux：`sb add vless -y --tag vless-1 --port 443 --mux`（加 `--mux-padding` 则同时开 padding）。不加时也能之后用 `sb mux on vless-1` 或 `sb mux on all` 开。
- 分享链接是标准 VLESS URI：`vless://<uuid>@<服务器>:<端口>?encryption=none&security=tls&sni=<域名>&type=tcp#<节点名>`；自签证书时多一个 `allowInsecure=1`，兼容 NekoBox / v2rayNG 等常见客户端。它也会出现在 `sb links`、Telegram 推送，以及按客户端分组的 Base64 内容里（v2rayNG 与 NekoBox / sing-box 两组）。
- 客户端要开 mux 时用 `sb mux client <节点名>` 拿 sing-box 出站 JSON；Xray / v2rayNG 请关掉客户端自己的 mux（与 sing-box mux 不兼容）。
- 它与菜单 **20** 的 Xray VLESS + TLS 不同：菜单 20 走独立 Xray sidecar（默认 XHTTP）并使用证书 `pcs` pin，菜单 35 走本机 sing-box，`sb mux` 直接可用。

## 管理器占用空间统计

管理菜单选 **23**，或运行 `sudo sb storage`（`sudo sb disk` 也可）。统计按 `du -sk` 的已分配空间估算，分别列出管理脚本/快捷命令/服务文件、`/etc/sing-box` 节点配置和证书、Xray sidecar 配置/证书/内核、管理器备份、管理器日志，并给出合计。它只读取这些指定路径，不扫描整个系统、不包括 sing-box 主程序和操作系统文件，也不会删除或修改内容。

## 节点服务保活/看门狗

这是**可选功能**，安装脚本和新增节点流程都不会自动启用。管理菜单选 **24**，也可用以下命令：

```bash
sudo sb watchdog enable
sudo sb watchdog status
sudo sb watchdog check
sudo sb watchdog disable
```

启用后，systemd 或 OpenRC 会监督 sing-box 和本脚本管理的 Xray sidecar。每分钟检查仍在运行的服务是否监听配置中的节点端口；若服务仍处于 active/running、但端口丢失，就尝试重启并再次核验。检查配置失败时不会盲目重启。已被管理员手动停止的服务会被跳过，不会自动启动；`check` 可手动立即执行同一检查和修复。

- **Debian / Ubuntu（systemd）**：仅在看门狗启用后，为 sing-box 及已安装的本脚本 Xray 服务增加 `Restart=always` 和无限启动重试设置，并每分钟运行一次健康检查。启用或停用时不重启节点服务；`systemctl stop` 的手动停服行为仍会被尊重。
- **Alpine（OpenRC）**：启用后安装一个独立的 OpenRC 看门狗服务，并监视仍在运行的节点端口。Alpine 官方 sing-box 服务默认最多自动重生 10 次；启用时会在 `/etc/conf.d/sing-box` 追加有独立标记的 `respawn_max=0`（无限重生）配置。若官方服务当时正在运行，脚本会先征求同意，再短暂重启一次以应用该设置。停用会移除管理器自己的监控服务与配置块；若官方服务正在运行且需要恢复原重生上限，脚本会提示并确认一次短暂重启。

当配置错误导致服务无法启动时，systemd/OpenRC 的自动重试可能持续发生；请先修复配置，或运行 `sudo sb watchdog disable` 停用。看门狗检查的是本机进程和监听端口，不代表公网可达，也不会检测云安全组、防火墙、DNS 或端到端网络。它无法防止管理员强制停服、主机断电、内核/服务管理器故障，也不能保证修复配置错误或端口被其他程序占用。参考：[systemd 服务重启语义](https://www.freedesktop.org/software/systemd/man/systemd.service.html)、[systemd 启动频率限制](https://www.freedesktop.org/software/systemd/man/systemd.unit.html)、[OpenRC `supervise-daemon`](https://github.com/OpenRC/openrc/blob/master/supervise-daemon-guide.md) 和 [Alpine 官方 sing-box 服务文件](https://gitlab.alpinelinux.org/alpine/aports/-/raw/master/community/sing-box/sing-box.initd)。

## Xray VLESS + TLS（默认 XHTTP）

脚本保留现有 sing-box 节点，并额外通过独立的 Xray sidecar 提供 VLESS + TLS。首次运行 `sb xray add` 或选择菜单“添加 VLESS + TLS”时，脚本会从 Xray 官方 GitHub Releases 下载适合本机架构的内核并核验 SHA-256；它不会覆盖系统已有的 Xray 二进制、服务或配置。

默认传输为 XHTTP `mode=auto`，也可以选择 RAW/TCP、WebSocket、gRPC 或 HTTPUpgrade。上游已将后三种传输标记为弃用，优先建议使用 XHTTP。脚本为每个节点生成独立的自签证书，并把证书 SHA-256 pin（分享链接的 `pcs` 参数）写进 VLESS 链接；这与关闭证书验证不同。导入端需支持 Xray 分享链接提案里的 `pcs` 参数，否则应改用受信任证书或在客户端手动配置证书指纹，不要盲目启用 insecure。

Xray 节点使用独立 TCP 端口，脚本不会自动改防火墙。创建节点后，按屏幕提示在系统防火墙和云安全组放行该 TCP 端口。安装步骤、支持方式与排查命令见 [Xray/XHTTP 安装说明](INSTALL_XRAY_CN.md)。

## 更新记录

- `2026.12.30.01`：新增 `sb import-clash <文件|URL>`（菜单 36）：把 Clash / mihomo 配置或订阅（也支持 Base64 / 纯文本分享链接列表）转换成 sing-box 出站，覆盖 Shadowsocks（含 2022、obfs / v2ray-plugin / shadow-tls 插件）、VMess、VLESS（TLS / Reality / Vision，WS / gRPC / H2 / HTTP / HTTPUpgrade）、Trojan、Hysteria2（obfs、端口跳跃）、Hysteria、TUIC v5、AnyTLS、WireGuard（endpoint）、Naive、SOCKS5、HTTP；不支持的节点（XHTTP、SSR、Snell、TUIC v4 等）逐个跳过并说明原因。默认合并进本机配置并加上 `proxy` / `auto` 分组，入站和原有路由不动（`--route` 可让指定入站走导入的节点），写入前备份、`sing-box check` 校验、失败自动回滚；`--output` 生成独立客户端配置。YAML 用 yq 或 python3 + PyYAML 解析，都没有时自动下载 yq。已有节点不受影响。
- `2026.12.29.01`：Reality SNI 按 VPS 所在机房 / 云厂商自动选择。用 ip-api.com（备用 ipinfo.io）识别 ASN，映射到同网络候选（AWS 优先 d1.awsstatic.com 等，见“按机房 / 云厂商自动选择 SNI”），再用 curl 实测 TLS 1.3 + h2 + 首页 200 不跳转，按 TLS 握手耗时（相同比总耗时）选最快的；`-y`、`--sni auto`、交互菜单选项 5 与“自动选择”提示都走这条路径，失败回退原有的按地区扫描 / `www.bing.com`。新增 `sb scan-sni --dc`、`--provider`、环境变量 `SB_REALITY_SNI` / `SB_SNI_PROVIDER` / `SB_SNI_AUTO=0`。已有节点不受影响。
- `2026.12.06.02`：默认低延迟。`install` 自动应用 `sb bbr` 内核参数（无 `bbr` 内核、OpenVZ / LXC 容器、已有不同的 `99-custom.conf` 时自动跳过，`--no-bbr` 关闭）；所有新建 TCP 入站（含 Telegram SOCKS5、端口转发、Argo 本地入站）都打开 `tcp_fast_open` 并显式写 `tcp_multi_path: false`；新建 Hysteria2 默认 `ignore_client_bandwidth`（客户端统一用 BBR，减少排队和抖动），可用 `--up-mbps` / `--down-mbps` 指定服务端带宽或 `--client-bandwidth` 保持旧行为，分享链接格式不变；交互添加 Reality 且 SNI 为默认 `www.bing.com` 时建议扫描最快的已验证 SNI。多路复用仍默认关闭；已有节点不受影响。

## 更新脚本

```bash
sb update
```

如果本地脚本版本比远端公开版本新，更新命令会拒绝降级，以免丢失本地功能；公开版本包含所需功能后，可用 `sb update` 更新，否则使用对应安装包。

## 从旧版本升级（已经装过本脚本的服务器）

旧版本没有 `sb`，而且如果当时在 IP 提示处直接回车，分享链接里会是 `YOUR_SERVER_IP`。使用本地安装包中的脚本重新运行 `install`，会创建 `sb`、清理官方示例节点并保留你已有的节点（服务会重启一下）。也可以按 [Xray/XHTTP 安装说明](INSTALL_XRAY_CN.md) 使用完整安装包更新。

```bash
chmod +x singbox-manager.sh
./singbox-manager.sh install
```

然后重新生成分享链接。脚本发现保存的是 `YOUR_SERVER_IP` 会自动重新识别公网 IP，回车确认即可：

```bash
sb links
```

从 `2026.11.20.1` 之前的版本升级时：原有菜单项、编号和 `sb` 子命令都不变，只是多出菜单 **27–31**（Trojan、Argo、SNI 扫描、Telegram 机器人）和 `sb add` / `sb argo` / `sb scan-sni` / `sb tg` 的新子命令。旧节点（包括旧的共享自签证书）不受影响；新增的 Hysteria2 / TUIC / AnyTLS / Trojan 节点会改用各自的证书文件。不需要也不应该重启已有节点。

## 已装过其他 sing-box 脚本

### 旧脚本已经删掉，只剩残留：自动清理

如果你已经卸载或手动删掉了旧脚本（例如 233boy 的 sing-box 脚本），但还留着下面这些东西，`install` 和打开菜单时会**先备份、再自动清理**，然后继续安装，不需要你手动处理：

- 失效的 `/usr/local/bin/sing-box`、`/usr/local/bin/sb` 链接（指向已经不存在的旧脚本）
- `/root/.bashrc` 里旧脚本加的 `alias sb=/usr/local/bin/sing-box` 和 `alias sing-box=/usr/local/bin/sing-box`（它们会让 `sb` 报 “No such file or directory”）
- 启动程序已经不存在的 sing-box 服务文件（systemd 的 `sing-box.service`，或 Alpine 的 `/etc/init.d/sing-box`）。清理后脚本会写入自己的服务文件并重启服务
- 旧脚本留下的空目录 `/etc/sing-box/sh`、`bin`、`conf`

备份保存在 `/root/singbox-leftovers-时间戳.tar.gz`。你的节点配置不会被改动。

如果清理掉了别名，当前这个终端里旧别名可能还在生效，运行下面这一行（或者重新登录 SSH）后再用 `sb`：

```bash
unalias sb sing-box 2>/dev/null; hash -r
```

### 旧脚本还在使用：脚本会停下

如果旧脚本还在使用（它的程序目录、节点目录、管理命令、服务或配置还在），本脚本会停下并列出发现的痕迹，**不会自动删除任何东西**。两个脚本不能同时管理同一个 sing-box。想继续用原来的脚本，就不要运行本脚本。

要换成本脚本，按屏幕上打印的命令操作。脚本会按你的系统（systemd 或 OpenRC）打印对应的命令，下面是 Debian 上的例子。第一段只做备份，不删除任何东西：

```bash
B=/root/old-singbox-$(date +%Y%m%d-%H%M%S).tar.gz
tar czf "$B" --ignore-failed-read /etc/sing-box /var/log/sing-box /etc/systemd/system/sing-box.service /etc/systemd/system/sing-box@.service /lib/systemd/system/sing-box.service /usr/local/bin/sing-box /usr/local/bin/sb /root/.bashrc
chmod 600 "$B"
ls -lh "$B"
```

Alpine 上备份命令里的服务文件是 `/etc/init.d/sing-box /etc/conf.d/sing-box`，停止服务用 `rc-service sing-box stop`，卸载用 `apk del sing-box`，以屏幕上打印的为准。

接下来分两种情况，脚本会自动判断并打印对应的命令：

**`/etc/sing-box/config.json` 已经是本脚本的格式**（例如你已经用本脚本加过节点）：会保留这份配置和你的节点，只删除旧脚本的部分。打印出的命令类似这样（具体路径以屏幕上为准）：

```bash
systemctl stop sing-box
rm -rf /etc/sing-box/sh /etc/sing-box/bin /etc/sing-box/conf /usr/local/bin/sing-box /usr/local/bin/sb
sed -i.bak -E '\#^alias (sb|sing-box)=/usr/local/bin/sing-box$#d' /root/.bashrc
unalias sb sing-box 2>/dev/null; hash -r
./singbox-manager.sh install
```

**配置还是旧脚本的格式**：旧脚本的节点会全部失效，请先确认不再需要，然后运行：

```bash
systemctl disable --now sing-box
dpkg -s sing-box >/dev/null 2>&1 && apt-get purge -y sing-box
rm -rf /etc/sing-box /var/log/sing-box
rm -f /etc/systemd/system/sing-box.service /etc/systemd/system/sing-box@.service /lib/systemd/system/sing-box.service /usr/local/bin/sing-box /usr/local/bin/sb
sed -i.bak -E '\#^alias (sb|sing-box)=/usr/local/bin/sing-box$#d' /root/.bashrc
systemctl daemon-reload
unalias sb sing-box 2>/dev/null; hash -r
./singbox-manager.sh install
```

说明：`tar` 提示某些文件 “Cannot stat” 是正常的，表示这台机器上本来就没有那个文件。`sed` 那一行只删除旧脚本加进 `/root/.bashrc` 的两条别名，原文件另存为 `/root/.bashrc.bak`。

如果 233boy 脚本还装了 Caddy（存在 `/etc/caddy/233boy` 目录），它通常占用 80/443 端口，会和 Reality 默认的 443 冲突。确定不再需要时，先备份再停用：

```bash
C=/root/old-caddy-$(date +%Y%m%d-%H%M%S).tar.gz
tar czf "$C" --ignore-failed-read /etc/caddy /lib/systemd/system/caddy.service /usr/local/bin/caddy
systemctl disable --now caddy
```

## 防火墙

脚本**不会**自动修改防火墙，你需要只放行实际使用的端口：

- Reality / VLESS + TLS（菜单 35）/ VMess / AnyTLS / Shadowsocks / Telegram SOCKS5 / Trojan / Xray VLESS + TLS：TCP
- Hysteria2 / TUIC：UDP
- 端口转发：按添加时选择的 `tcp` / `udp` / `both` 放行
- Argo：本机 WebSocket 入站只监听 `127.0.0.1`，不用对外放行；只要本机可出站访问 Cloudflare

使用 UFW 时的示例（按你实际的节点端口修改）：

```bash
ufw allow 443/tcp
ufw allow 8443/udp
ufw allow 9443/udp
ufw allow 10443/tcp
ufw allow 11443/tcp
ufw allow 1080/tcp
```

Alpine 通常没有 UFW，默认也不拦截入站。如果你自己配置了 iptables / nftables，可以用下面的命令查看现有规则：

```bash
iptables -S
```

```bash
nft list ruleset
```

别忘了同时检查 VPS 服务商后台的云防火墙 / 安全组。通过 SSH 远程操作时，先确认 SSH 端口已经放行，再启用防火墙，以免把自己锁在外面。

## 注意事项

- **官方示例节点**：sing-box 官方安装包（deb 和 apk 都一样）会附带一个示例配置，里面有一个监听 8080 端口的 Shadowsocks 节点，密码是公开的。本脚本在安装和打开菜单时会先备份配置，再把这个示例节点移除。
- **自签证书**：Hysteria2、TUIC、AnyTLS、Trojan 每次添加节点时**各生成一张独立的自签证书**（`/etc/sing-box/certs/<节点名>.crt|.key`，RSA 2048，CN/SAN 为节点域名或 IP，有效期 825 天）。客户端需要开启“允许不安全证书 / insecure”，分享链接里已经带上这个参数。想用受信任证书（例如 acme.sh / Let's Encrypt）就加 `--cert/--key`，链接会自动去掉 `insecure`。
- **旧版共享证书**：早于本版本创建的 Hysteria2 / TUIC / AnyTLS 节点仍指向 `/etc/sing-box/certs/server.crt`，脚本不会改动或删除它；新节点不再使用共享证书。
- **Trojan**：入站依赖 TLS，必须配证书；删节点时不会自动删除证书文件（防止误删复用的证书）。
- **Argo / cloudflared**：内核从 Cloudflare 官方 GitHub Releases 下载到 `/usr/local/bin/cloudflared`，每个节点一个服务 `cloudflared-<节点名>`。快速隧道的 `trycloudflare.com` 域名无可用性保证、重启会变（用 `sb argo url <名称>` 刷新）；命名隧道的域名和回源规则在 Cloudflare 后台配置，脚本只负责本机部分。
- **Telegram 机器人**：Token 和 chat_id 存在 `/etc/sing-box/manager/tgbot.conf`（600），机器人以 root 运行，等同服务器 `sb` 权限；只用在自己的私聊或私有群，并只把 chat_id 填给信任的人。
- **Xray 自签证书**：每个 Xray VLESS + TLS 节点独立生成 RSA 2048 自签证书（有效期 825 天），并在链接中使用 `pcs` 做 SHA-256 pin；不使用 `allowInsecure`。
- **Xray sidecar 文件**：二进制 `/usr/local/bin/singbox-xray`，配置 `/etc/singbox-xray/config.json`，服务名 `singbox-xray`，证书与节点元数据存放在 `/etc/singbox-xray/`。这些路径与本脚本的 sing-box 配置相互独立。
- **AnyTLS 链接格式**：不同客户端对 `anytls://` 链接的参数要求可能不一样，导入前请对照客户端文档。
- **凭据文件**：`/etc/sing-box/manager/*.json` 包含节点密码等敏感信息，只有 root 可读，请勿外传。中转记录里也保存了落地节点的信息。
- **自动备份**：每次添加或删除节点、中转、转发前，旧配置都会备份到 `/var/backups/sing-box-manager/config-时间戳.json`。
- **Alpine 日志**：OpenRC 下 sing-box 的日志写在 `/var/log/sing-box.log`，超过 20MB 时，重启服务会只保留最后 5000 行。

## 文件位置

| 路径 | 用途 |
| --- | --- |
| `/usr/local/bin/sb` | 快捷命令（本脚本的副本） |
| `/etc/sing-box/config.json` | sing-box 主配置 |
| `/etc/sing-box/manager/` | 节点凭据和服务器地址（`server-host`） |
| `/etc/sing-box/manager/relays/` | 中转和端口转发记录 |
| `/etc/sing-box/certs/` | 自签证书（每个 TLS 节点一个 `<节点名>.crt/.key`；旧节点用 `server.crt`） |
| `/etc/sing-box/manager/sni-scan.json` | 最近一次 Reality SNI 扫描结果 |
| `/etc/sing-box/manager/clash-import.json` | 上次 `sb import-clash` 导入的来源和出站名称（再次导入 / `clear` 时用来替换或删除） |
| `/usr/local/bin/singbox-yq` | 导入 Clash YAML 时自动下载的 yq（仅在没有 yq 和 PyYAML 时） |
| `/etc/sing-box/manager/argo/` | Argo 节点记录与命名隧道 Token（root only） |
| `/usr/local/bin/cloudflared` | Argo 隧道内核（首次添加 Argo 节点时下载） |
| `/etc/systemd/system/cloudflared-<节点名>.service` / `/etc/init.d/cloudflared-<节点名>` | 每个 Argo 节点的隧道服务 |
| `/var/log/cloudflared-<节点名>.log` | Argo 隧道日志（快速隧道域名也在这里，可用 `sb argo url` 刷新） |
| `/etc/sing-box/manager/tgbot.conf` | Telegram 机器人 Token / chat_id / 自动推送开关（600） |
| `/etc/systemd/system/sing-box-tgbot.service` / `/etc/init.d/sing-box-tgbot` | Telegram 机器人服务（仅 `sb tg enable` 后创建） |
| `/var/log/sing-box-tgbot.log` / `journalctl -u sing-box-tgbot` | Telegram 机器人日志 |
| `/var/backups/sing-box-manager/` | 配置备份 |
| `/etc/systemd/system/sing-box.service` | Debian / Ubuntu / AlmaLinux：systemd 服务（只在官方安装包没有提供时才由脚本创建） |
| `/etc/init.d/sing-box` | Alpine：OpenRC 服务（优先使用官方 apk 包自带的，没有时由脚本创建） |
| `/etc/conf.d/sing-box` | Alpine：OpenRC 服务设置（含日志位置；看门狗启用时可加 `respawn_max=0` 管理块） |
| `/var/log/sing-box.log` | Alpine：sing-box 日志 |
| `/usr/local/bin/singbox-xray` | Xray sidecar 内核（首次添加 Xray 节点时安装） |
| `/etc/singbox-xray/config.json` | Xray 入站配置 |
| `/etc/singbox-xray/manager/` | Xray 节点元数据（root only） |
| `/etc/singbox-xray/certs/` | Xray 节点自签证书和私钥 |
| `/etc/systemd/system/singbox-xray.service` / `/etc/init.d/singbox-xray` | Xray sidecar 服务文件 |
| `/etc/systemd/system/singbox-manager-watchdog.*` / `/etc/init.d/singbox-manager-watchdog` | 可选看门狗服务与定时检查（仅启用后创建） |
| `/var/log/singbox-manager-watchdog.log` | Alpine：看门狗日志（仅启用后创建） |
| `/var/backups/singbox-xray/` | Xray 配置备份 |

## 常用排查命令

不分系统都能用：

```bash
sb status
```

查看 Xray sidecar：

```bash
sb xray status
sb xray log
sb xray check
```

查看 Argo 隧道和 Telegram 机器人：

```bash
sb argo list
sb argo log argo-1
sb tg status
sb tg logs
```

```bash
sb log
```

```bash
sb check
```

```bash
ss -lntup
```

Debian / Ubuntu：

```bash
systemctl status sing-box
```

```bash
journalctl -u sing-box -n 100 --no-pager
```

Alpine：

```bash
rc-service sing-box status
```

```bash
tail -n 100 /var/log/sing-box.log
```
