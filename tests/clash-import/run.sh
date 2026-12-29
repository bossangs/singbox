#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC1090  # OPTS / 路径变量来自 source 进来的脚本
# import-clash 的离线测试：不需要 root，不碰 /etc/sing-box，不重启任何服务。
# 用法：SING_BOX=/path/to/sing-box [YQ=/path/to/yq] bash tests/clash-import/run.sh
#   不给 SING_BOX 时自动下载 GitHub 上最新的 sing-box 发布包（与 install 安装的版本一致）。
set -Eeuo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ✔ $*"; }
bad() { FAIL=$((FAIL + 1)); echo "  ✘ $*"; }
expect() { local d="$1"; shift; if "$@" >/dev/null; then ok "$d"; else bad "$d"; fi; }

if [[ -z "${SING_BOX:-}" ]]; then
  v="$(curl -fsSI https://github.com/SagerNet/sing-box/releases/latest | tr -d '\r' | sed -n 's#^[Ll]ocation: .*/tag/v##p')"
  case "$(uname -m)" in x86_64) a=amd64 ;; aarch64) a=arm64 ;; *) echo "unsupported arch"; exit 2 ;; esac
  curl -fsSL -o "$T/sb.tgz" "https://github.com/SagerNet/sing-box/releases/download/v${v}/sing-box-${v}-linux-${a}.tar.gz"
  tar -xzf "$T/sb.tgz" -C "$T"
  SING_BOX="$(find "$T" -type f -name sing-box | head -n1)"
fi
echo "sing-box: $("$SING_BOX" version | head -n1)"

# 载入脚本里的函数（去掉最后一行 main "$@"），把路径都指到临时目录，服务相关函数换成空操作
LIB="$T/lib.sh"
sed '$d' "$ROOT/singbox-manager.sh" >"$LIB"
# 每个子 shell 先在顶层 source "$LIB"（函数里 source 会把 declare 变成局部变量），再调用 load 设置路径
load() {
  trap - ERR
  CONF_DIR="$T/etc"; CONF="$CONF_DIR/config.json"; DATA="$CONF_DIR/manager"; CERT_DIR="$CONF_DIR/certs"
  BACKUP_DIR="$T/backup"; CLASH_META="$DATA/clash-import.json"; YQ_BIN="$T/no-such-yq"; RELAY_DIR="$DATA/relays"
  SB="$SING_BOX"; INIT_SYS=systemd; NONINT=1; OPTS=()
  reload_service() { :; }; svc_healthy() { :; }; svc_restart() { :; }; self_cmd() { echo sb; }
  mkdir -p "$CONF_DIR" "$DATA" "$BACKUP_DIR"
}
server_config() {
  mkdir -p "$T/etc"
  cat >"$T/etc/config.json" <<'JSON'
{
  "log": {"level": "info", "timestamp": true},
  "inbounds": [
    {"type": "shadowsocks", "tag": "ss-1", "listen": "::", "listen_port": 18388, "method": "2022-blake3-aes-128-gcm", "password": "UuxZ6VrA/tQtZsmsg1jcAQ=="},
    {"type": "mixed", "tag": "mixed-1", "listen": "127.0.0.1", "listen_port": 12080}
  ],
  "outbounds": [{"type": "direct", "tag": "direct"}, {"type": "block", "tag": "block"}],
  "route": {"final": "direct"}
}
JSON
  cp "$T/etc/config.json" "$T/orig.json"
}

EXPECT_SKIP='["Bad Reality key (skip)","Bad cipher (skip)","No server (skip)","SOCKS5 TLS (skip)","SS restls (skip)","SSR (skip)","Snell (skip)","TUIC v4 (skip)","VLESS XHTTP (skip)"]'

echo "== 1. YAML → 独立客户端配置（python3 + PyYAML）"
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "$(dirname "${YQ:-/nonexistent}")" | paste -sd:)"
  OPTS[output]="$T/client-py.json"
  cmd_import_clash "$HERE/fixture.yaml" >"$T/log1.txt" 2>&1 || { cat "$T/log1.txt"; exit 1; }
) && ok "import 成功" || bad "import 失败"
cat "$T/log1.txt"
expect "解析工具是 PyYAML" grep -q 'PyYAML' "$T/log1.txt"
C="$T/client-py.json"
expect "sing-box check 通过" "$SING_BOX" check -c "$C"
expect "跳过 10 个：预期的 9 个不支持 / 有误的节点 + 1 个非对象条目" grep -q '跳过 10 个' "$T/log1.txt"
for n in $(jq -r '.[] | @base64' <<<"$EXPECT_SKIP"); do
  name="$(base64 -d <<<"$n")"
  expect "已跳过并说明原因：$name" grep -qF -- "  - $name" "$T/log1.txt"
done
expect "其余 38 个节点全部转换（含 2 个 WireGuard endpoint）" jq -e '([.outbounds[] | select(.type != "selector" and .type != "urltest" and .type != "direct" and .type != "shadowtls")] | length) + (.endpoints | length) == 38' "$C"
expect "每种协议都有：ss vmess vless trojan hysteria2 hysteria tuic anytls naive socks http shadowtls" \
  jq -e '[.outbounds[].type] as $t | all(("shadowsocks","vmess","vless","trojan","hysteria2","hysteria","tuic","anytls","naive","socks","http","shadowtls","selector","urltest"); . as $x | $t | index($x) != null)' "$C"
expect "WireGuard 是 endpoint（2 个）" jq -e '[.endpoints[] | select(.type == "wireguard")] | length == 2' "$C"
expect "WireGuard reserved：数组和 Base64 都转成 [1,2,3]" jq -e '[.endpoints[].peers[0].reserved] == [[1,2,3],[1,2,3]]' "$C"
expect "WireGuard 地址补上前缀长度" jq -e '.endpoints[0].address == ["172.16.0.2/32","fd01:5ca1:ab1e::2/128"]' "$C"
expect "重名节点去重：HK 01 / HK 01-2" jq -e '[.outbounds[].tag] | index("HK 01") != null and index("HK 01-2") != null' "$C"
expect "节点名 proxy 与分组冲突，改成 proxy-2" jq -e '[.outbounds[] | select(.tag == "proxy-2")] | length == 1' "$C"
expect "没名字的节点用 类型-地址 命名" jq -e '[.outbounds[] | select(.tag == "shadowsocks-198.51.100.82")] | length == 1' "$C"
expect "dialer-proxy → detour" jq -e '.outbounds[] | select(.tag == "Chained via HK") | .detour == "HK 01"' "$C"
expect "dialer-proxy 指向不存在的节点时去掉 detour" jq -e '.outbounds[] | select(.tag == "Chained missing") | has("detour") | not' "$C"
expect "ShadowTLS：ss 走 detour 到辅助出站" jq -e '(.outbounds[] | select(.tag == "SS ShadowTLS v3") | .detour) as $d | [.outbounds[] | select(.tag == $d and .type == "shadowtls" and .version == 3)] | length == 1' "$C"
expect "ShadowTLS 辅助出站不在 proxy / auto 分组里" jq -e '(.outbounds[] | select(.tag == "auto") | .outbounds) | index("SS ShadowTLS v3-shadowtls") == null' "$C"
expect "Reality：pbk / sid / uTLS / flow" jq -e '.outbounds[] | select(.tag == "VLESS Reality Vision") | .flow == "xtls-rprx-vision" and .tls.reality.public_key == "xXvvTf246vQi-cfiJZrH8Autw2QP7OVPELwIuOvTQGg" and .tls.reality.short_id == "6ba85179e30d4fc2" and .tls.utls.enabled and .tls.server_name == "www.apple.com"' "$C"
expect "ws path ?ed=2048 → max_early_data" jq -e '.outbounds[] | select(.tag == "VMess WS TLS") | .transport.path == "/vmws" and .transport.max_early_data == 2048 and .tls.server_name == "ws.example.com"' "$C"
expect "YAML 锚点 / 合并键（<<:）生效" jq -e '.outbounds[] | select(.tag == "VLESS TLS WS") | .tls.insecure == true and .tls.utls.fingerprint == "chrome"' "$C"
expect "v2ray-http-upgrade → httpupgrade" jq -e '.outbounds[] | select(.tag == "VLESS HTTPUpgrade") | .transport.type == "httpupgrade" and .transport.host == "hu.example.com"' "$C"
expect "Hysteria2：端口跳跃 / obfs / 带宽" jq -e '.outbounds[] | select(.tag == "Hy2 obfs ports") | .server_ports == ["443:443","20000:30000"] and .hop_interval == "30s" and .obfs.type == "salamander" and .up_mbps == 50 and .down_mbps == 1000' "$C"
expect "TUIC：心跳 / 0-RTT / 拥塞控制" jq -e '.outbounds[] | select(.tag == "TUIC v5") | .heartbeat == "10000ms" and .zero_rtt_handshake and .congestion_control == "bbr"' "$C"
expect "SS 2022 UoT + TFO" jq -e '.outbounds[] | select(.tag == "SS 2022 256 UoT") | .udp_over_tcp.version == 2 and .tcp_fast_open and .server_port == 8390' "$C"
expect "obfs 插件" jq -e '.outbounds[] | select(.tag == "SS obfs http") | .plugin == "obfs-local" and .plugin_opts == "obfs=http;obfs-host=bing.com"' "$C"
expect "v2ray-plugin 插件" jq -e '.outbounds[] | select(.tag == "SS v2ray-plugin") | .plugin == "v2ray-plugin" and (.plugin_opts | test("tls")) ' "$C"
expect "smux → multiplex" jq -e '.outbounds[] | select(.tag == "Trojan TCP") | .multiplex.protocol == "h2mux" and .multiplex.padding' "$C"
expect "selector proxy 默认 auto，urltest 含全部节点" jq -e '(.outbounds[] | select(.tag == "proxy")) as $p | (.outbounds[] | select(.tag == "auto")) as $a | $p.default == "auto" and ($p.outbounds[0] == "auto") and ($a.outbounds | length) == (($p.outbounds | length) - 1)' "$C"
expect "提示了 HTTP 伪装与证书指纹" bash -c "grep -q 'HTTP 伪装' '$T/log1.txt' && grep -q '证书指纹' '$T/log1.txt'"

if [[ -n "${YQ:-}" ]]; then
  echo "== 2. 同一份 YAML 用 yq（mikefarah）解析，结果应与 PyYAML 完全一致"
  (
    # shellcheck disable=SC1090
    source "$LIB"; load
    mkdir -p "$T/yqbin"; ln -sf "$YQ" "$T/yqbin/yq"; PATH="$T/yqbin:$PATH"
    OPTS[output]="$T/client-yq.json"
    cmd_import_clash "$HERE/fixture.yaml" >"$T/log2.txt" 2>&1 || { cat "$T/log2.txt"; exit 1; }
  ) && ok "import 成功" || bad "import 失败"
  expect "解析工具是 yq" grep -q 'yqbin/yq' "$T/log2.txt"
  expect "两种解析结果一致" cmp -s <(jq -S . "$T/client-py.json") <(jq -S . "$T/client-yq.json")
fi

echo "== 3. 合并进本机服务端配置（--route mixed-1）"
server_config
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  OPTS[route]="mixed-1"
  cmd_import_clash "$HERE/fixture.yaml" >"$T/log3.txt" 2>&1 || { cat "$T/log3.txt"; exit 1; }
) && ok "merge 成功" || bad "merge 失败"
tail -n 4 "$T/log3.txt"
M="$T/etc/config.json"
expect "合并后 sing-box check 通过" "$SING_BOX" check -c "$M"
expect "入站完全没变" cmp -s <(jq -S .inbounds "$T/orig.json") <(jq -S .inbounds "$M")
expect "route.final 仍是 direct，direct 仍是第一个出站" jq -e '.route.final == "direct" and .outbounds[0].tag == "direct"' "$M"
expect "加了 mixed-1 → proxy 的路由规则" jq -e '.route.rules[0] == {inbound:["mixed-1"], outbound:"proxy"}' "$M"
expect "修改前做了备份" bash -c "ls '$T/backup'/config-*.json >/dev/null 2>&1"
N1="$(jq '[.outbounds[], .endpoints[]?] | length' "$M")"

echo "== 4. 再导入一次：替换上次导入的节点，不重复"
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  OPTS[route]="mixed-1"
  cmd_import_clash "$HERE/fixture.yaml" >"$T/log4.txt" 2>&1 || { cat "$T/log4.txt"; exit 1; }
) && ok "re-import 成功" || bad "re-import 失败"
expect "出站数量不变（$N1）" test "$(jq '[.outbounds[], .endpoints[]?] | length' "$M")" = "$N1"
expect "标签没有重复" jq -e '[.outbounds[].tag, .endpoints[]?.tag] | length == (unique | length)' "$M"
expect "只有一条 proxy 路由规则" jq -e '[.route.rules[] | select(.outbound == "proxy")] | length == 1' "$M"
expect "没有出现 HK 01-3 / proxy-3 之类的递增名" jq -e '[.outbounds[].tag] | (index("HK 01-3") == null and index("proxy-3") == null)' "$M"

echo "== 5. 校验失败时回滚"
cp "$M" "$T/before-rollback.json"
cat >"$T/fake-sb" <<EOF
#!/usr/bin/env bash
# 单节点预检放行；整份配置（带 inbounds）校验时故意失败
if [[ "\$1" == check ]] && jq -e '.inbounds' "\$3" >/dev/null 2>&1; then echo "FATAL fake failure" >&2; exit 1; fi
exec "$SING_BOX" "\$@"
EOF
chmod +x "$T/fake-sb"
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  SB="$T/fake-sb"
  cmd_import_clash "$HERE/fixture.yaml" >"$T/log5.txt" 2>&1
) && bad "应当失败" || ok "导入按预期失败"
expect "提示已恢复" grep -q '已恢复修改前的配置' "$T/log5.txt"
expect "配置与失败前完全相同" cmp -s "$T/before-rollback.json" "$M"

echo "== 6. 已有不是本功能导入的 proxy 出站时拒绝覆盖"
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  jq '.outbounds += [{type:"direct", tag:"auto"}]' "$T/orig.json" >"$T/etc/config.json"; rm -f "$CLASH_META"
  cmd_import_clash "$HERE/fixture.yaml" >"$T/log6.txt" 2>&1
) && bad "应当拒绝" || ok "已拒绝"
expect "提示 proxy / auto 冲突" grep -q '名为 proxy 或 auto' "$T/log6.txt"

echo "== 7. clear：恢复成导入前"
server_config
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  OPTS[route]="mixed-1"
  cmd_import_clash "$HERE/fixture.yaml" >/dev/null 2>&1
  OPTS=()
  cmd_import_clash clear >"$T/log7.txt" 2>&1
) && ok "clear 成功" || bad "clear 失败"
expect "清除后与原配置一致" cmp -s <(jq -S . "$T/orig.json") <(jq -S . "$T/etc/config.json")

echo "== 8. 分享链接列表（纯文本 + Base64）"
cat >"$T/links.txt" <<'EOF'
vless://e7667e55-ccc3-4592-b9ab-dcc4c785d929@198.51.100.20:443?encryption=none&security=reality&sni=www.apple.com&fp=chrome&pbk=xXvvTf246vQi-cfiJZrH8Autw2QP7OVPELwIuOvTQGg&sid=6ba85179e30d4fc2&type=tcp&flow=xtls-rprx-vision#Link%20Reality
hysteria2://hy2pass@hy2.example.com:443/?sni=hy2.example.com&insecure=1&obfs=salamander&obfs-password=x#Link%20Hy2
tuic://e7667e55-ccc3-4592-b9ab-dcc4c785d929:pw@tuic.example.com:443?congestion_control=bbr&alpn=h3&sni=tuic.example.com#Link%20TUIC
anytls://pw@anytls.example.com:443/?sni=anytls.example.com#Link%20AnyTLS
ss://YWVzLTEyOC1nY206cGFzcw@198.51.100.1:8388#Link%20SS
trojan://tjpass@tj.example.com:443?security=tls&sni=tj.example.com&type=ws&path=%2Fws#Link%20Trojan
vmess://eyJ2IjoiMiIsInBzIjoiTGluayBWTWVzcyIsImFkZCI6IjE5OC41MS4xMDAuMTAiLCJwb3J0IjoiMTAwODYiLCJpZCI6ImU3NjY3ZTU1LWNjYzMtNDU5Mi1iOWFiLWRjYzRjNzg1ZDkyOSIsImFpZCI6IjAiLCJzY3kiOiJhdXRvIiwibmV0IjoidGNwIiwidGxzIjoiIn0=
ssr://abcdef
vless://broken-link
EOF
base64 -w0 "$T/links.txt" >"$T/links.b64"
for f in links.txt links.b64; do
  (
    # shellcheck disable=SC1090
    source "$LIB"; load
    OPTS[output]="$T/client-$f.json"
    cmd_import_clash "$T/$f" >"$T/log-$f.txt" 2>&1 || { cat "$T/log-$f.txt"; exit 1; }
  ) && ok "$f 导入成功" || bad "$f 导入失败"
  expect "$f：7 个节点通过 sing-box check，2 个跳过" bash -c "\"$SING_BOX\" check -c '$T/client-$f.json' && jq -e '[.outbounds[] | select(.type != \"selector\" and .type != \"urltest\" and .type != \"direct\")] | length == 7' '$T/client-$f.json' >/dev/null && grep -q '跳过 2 个' '$T/log-$f.txt'"
  expect "$f：节点名取自 #备注 / VMess ps" jq -e '[.outbounds[].tag] | index("Link Reality") != null and index("Link VMess") != null' "$T/client-$f.json"
done
head -n 3 "$T/log-links.b64.txt"

echo "== 9. 不是 Clash 也不是链接列表时给出明确错误"
printf 'hello: world\n' >"$T/junk.yaml"
( source "$LIB"; load; OPTS[output]="$T/x.json"; cmd_import_clash "$T/junk.yaml" >"$T/log9.txt" 2>&1 ) && bad "应当失败" || ok "按预期失败"
expect "错误信息说明原因" grep -q '没有找到节点' "$T/log9.txt"

echo "== 10. 菜单交互：输入来源 → 选合并 → 选入站"
server_config
(
  # shellcheck disable=SC1090
  source "$LIB"; load
  NONINT=0
  printf '%s\n1\nmixed-1\n' "$HERE/fixture.yaml" | cmd_import_clash >"$T/log10.txt" 2>&1 || { cat "$T/log10.txt"; exit 1; }
) && ok "交互导入成功" || bad "交互导入失败"
expect "交互导入后 sing-box check 通过且 mixed-1 走 proxy" bash -c "\"$SING_BOX\" check -c '$T/etc/config.json' && jq -e '.route.rules[0].outbound == \"proxy\"' '$T/etc/config.json'"

if [[ "${SKIP_NET:-0}" != 1 ]]; then
  echo "== 11. 没有 yq 也没有 PyYAML 时自动下载 yq"
  (
    # shellcheck disable=SC1090
    source "$LIB"; load
    YQ_BIN="$T/auto/singbox-yq"; mkdir -p "$T/auto"
    have() { [[ "$1" != python3 ]] && command -v "$1" >/dev/null 2>&1; }
    PATH="$(echo "$PATH" | tr ':' '\n' | grep -v "$(dirname "${YQ:-/nonexistent}")" | paste -sd:)"
    OPTS[output]="$T/client-auto.json"
    cmd_import_clash "$HERE/fixture.yaml" >"$T/log11.txt" 2>&1 || { cat "$T/log11.txt"; exit 1; }
  ) && ok "自动安装 yq 后导入成功" || bad "自动安装 yq 失败"
  expect "用的是自动下载的 singbox-yq" grep -q 'auto/singbox-yq' "$T/log11.txt"
  expect "结果与 PyYAML 一致" cmp -s <(jq -S . "$T/client-py.json") <(jq -S . "$T/client-auto.json")
fi

echo
echo "通过 $PASS 项，失败 $FAIL 项"
(( FAIL == 0 ))
