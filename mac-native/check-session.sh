#!/bin/sh
# Passive read-only observer. Does not print endpoints, profile entries, tokens or filenames.
set -eu
export LC_ALL=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
app='/Applications/Claude C++.app'
folder="$HOME/Library/Application Support/MiniCage"
desktop="$folder/Packages/Application-19.56994.1/Claude.app"
state=/private/var/run/local.minicage.guard
no(){ echo "未确认 • $1" >&2; exit 1; }
ok(){ echo "已确认 • $1"; }
[ -d "$app" ] && [ -d "$desktop" ] || no '未找到本机的两个应用'
codesign --verify --strict --deep "$app" 2>/dev/null || no 'Claude C++ 本地签名'
codesign --verify --strict --deep -R='anchor apple generic and identifier "com.anthropic.claudefordesktop" and certificate leaf[subject.OU] = "Q6L2SF6YDW"' "$desktop" 2>/dev/null || no '官方 Claude 签名'
ok '两份应用的完整性及 Anthropic 开发者标识'
[ -r "$state" ] && [ ! -L "$state" ] && [ "$(stat -f '%u' "$state")" = 0 ] || no '防护会话。请先从 Claude C++ 打开官方客户端'
read -r launcher guard user status stamp < "$state"
[ "$(id -u)" = "$user" ] && [ "$status" = 'ready' ] || no '当前会话尚未就绪'
case "$stamp" in *[!0-9]*|'') no '防护时间无效';; esac
age=$(($(date +%s)-stamp))
[ "$age" -ge -1 ] && [ "$age" -lt 6 ] || no '防护心跳超时'
[ "$(ps -p "$launcher" -o comm=)" = "$app/Contents/MacOS/Claude C++" ] || no '启动器进程'
[ "$(ps -p "$guard" -o comm=)" = "$app/Contents/Helpers/NetworkGuard" ] || no '防护进程'
ok '防护进程与启动器处于同一会话'
for d in Native Native/Profile Native/tmp Native/Work Native/Config; do
  [ -d "$folder/$d" ] && [ ! -L "$folder/$d" ] && [ "$(stat -f '%u:%OLp' "$folder/$d")" = "$user:700" ] || no '个人数据目录权限'
done
ok '专用目录属于当前用户，权限 0700'
scutil --proxy | grep -qF 'http://127.0.0.1:38483/claude.pac' || no '临时代理配置'
scutil --proxy | grep -qF 'ProxyAutoConfigEnable : 1' || no '临时代理开关'
count=$(scutil --dns | awk '/^resolver #/{matchdom=p=0} /domain *: (claude\.ai|claude\.com|anthropic\.com|claudeusercontent\.com|claudeusercontent\.net|claude\.site|claudeassets\.com|anthropicusercontent\.com|claudeusercontent\.ai|hcaptcha\.com|hcaptcha\.net|challenges\.cloudflare\.com)$/{matchdom=1} /nameserver.*: 127\.0\.0\.1$/{p=1} /port *: 38484$/{if (matchdom&&p) n++} END{print 0+n}')
[ "$count" -eq 12 ] || no '专用 DNS 配置'
ok '本机代理与 12 个域名后缀的 DNS 配置'
members=$(ps -ax -o pid=,uid=,gid=,comm= | awk -v path="$desktop/Contents/" 'index($0,path){print $1,$2,$3}')
[ -n "$members" ] || no '官方客户端尚未运行'
echo "$members" | awk -v uid="$user" '$2!=uid||$3!=61{bad=1} END{exit bad+0}' || no '客户端进程分组'
pids=$(echo "$members" | awk '{print $1}' | paste -s -d, -)
n=$(echo "$members" | awk 'END{print NR}')
ok "本次采到 $n 个官方应用进程，全部处于受保护组"
links=$(lsof -nP -a -p "$pids" -iTCP -sTCP:ESTABLISHED -Fn 2>/dev/null | awk '/^n/{print}')
[ -n "$links" ] || no '暂时没有已建立的 TCP 连接。请在有连接时重新检查'
echo "$links" | awk '!/->127\.0\.0\.1:38483$/{bad=1} END{exit bad+0}' || no '发现未指向专用代理的 TCP 连接，请退出并检查'
m=$(echo "$links" | awk 'END{print NR}')
ok "采到的 $m 条已建立 TCP 连接全部指向本机专用代理"
echo '这是离线快照。出口复测和主动拦截测试请用启动器的「桌面自检」。'

