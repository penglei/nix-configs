#!/bin/bash
# 停止或恢复电脑管家企业版（QQPCMgr，随 iOA 一起安装）的后台服务。
# 退出 iOA 不会停掉这套组件，它由 launchd 在开机时拉起。
#
#   sudo tencent-security.sh stop     停止；重启电脑后会自动恢复
#   sudo tencent-security.sh start    恢复
#   tencent-security.sh status        查看状态，不需要 root

set -u

# 这套组件只有两个 launchd 任务，其余进程都是 runmgr 的子进程或按需启动的 XPC 服务。
DAEMONS=(com.tencent.QQPCGuardMonitor com.tencent.runmgr)
AGENT=com.tencent.QQPCMgr

# 按可执行文件路径匹配进程，用来清理和核对。
PROC_PATTERN='/Library/QQPCMgr\.localized/|/Applications/\.QQPCMgrModules/'

running() {
    ps axo pid,user,comm | grep -E -e "$PROC_PATTERN" | grep -v grep
}

# 控制台当前登录的用户，登录项要操作它的 gui 域。
# sudo 会沿用用户的 PATH，可能解析到 nix 的 GNU stat，所以写绝对路径。
console_uid() {
    /usr/bin/stat -f %u /dev/console
}

bootout() {
    launchctl bootout "$1/$2" 2>/dev/null || true
}

stop() {
    local uid i
    uid=$(console_uid)

    # 先停守护进程，否则它会把其他进程重新拉起来。
    bootout system com.tencent.QQPCGuardMonitor
    for i in "${DAEMONS[@]}"; do
        bootout system "$i"
    done
    bootout "gui/$uid" "$AGENT"

    # 子进程和 XPC 服务不属于任何 launchd 任务，只能按路径结束。
    pkill -TERM -f "$PROC_PATTERN" 2>/dev/null
    for i in 1 2 3 4 5; do
        pgrep -f "$PROC_PATTERN" >/dev/null 2>&1 || break
        sleep 1
    done
    pkill -KILL -f "$PROC_PATTERN" 2>/dev/null

    # 留出时间，确认没有被守护进程重新拉起。
    sleep 3
    if pgrep -f "$PROC_PATTERN" >/dev/null 2>&1; then
        echo "停止失败，以下进程仍在运行：" >&2
        running >&2
        exit 1
    fi
    echo "已停止。重启电脑或运行 start 可以恢复。"
}

start() {
    local uid
    uid=$(console_uid)

    launchctl bootstrap system /Library/LaunchDaemons/com.tencent.runmgr.plist 2>&1 | grep -v 'already loaded' || true
    launchctl bootstrap system /Library/LaunchDaemons/com.tencent.QQPCGuardMonitor.plist 2>&1 | grep -v 'already loaded' || true
    launchctl bootstrap "gui/$uid" /Library/LaunchAgents/$AGENT.plist 2>&1 | grep -v 'already loaded' || true

    sleep 3
    if pgrep -f "$PROC_PATTERN" >/dev/null 2>&1; then
        echo "已恢复。"
        status
    else
        echo "恢复失败，没有进程在运行。" >&2
        exit 1
    fi
}

status() {
    local procs
    procs=$(running)
    if [ -z "$procs" ]; then
        echo "已停止。"
    else
        echo "运行中："
        echo "$procs"
    fi
}

require_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "需要 root：请用 sudo 运行。" >&2
        exit 1
    fi
}

case "${1:-}" in
    stop) require_root; stop ;;
    start) require_root; start ;;
    status) status ;;
    *)
        echo "用法：$0 stop|start|status" >&2
        exit 2
        ;;
esac
