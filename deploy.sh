#!/usr/bin/env bash
# deploy.sh - Linux 宿主机一键部署 PartyMode Mod 至 Steam Proton 目录并实时监控 UE4SS.log
# 用法:
#   ./deploy.sh                         # 自动探测 Steam 库并同步代码，随后监听 UE4SS.log
#   ./deploy.sh --no-watch              # 仅同步代码，不启动 tail -f
#   ./deploy.sh --keep-config           # 同步时保留目标目录中已修改的 party_config.json
#   ./deploy.sh --game-dir "/path/to/PUKEY GODDESS SHOT TRICK"

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD_NAME="PartyMode"
MOD_SRC="${SCRIPT_DIR}/${MOD_NAME}"

GAME_DIR_OVERRIDE=""
WATCH_LOG=1
KEEP_CONFIG=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --game-dir)
            GAME_DIR_OVERRIDE="${2:-}"
            shift 2
            ;;
        --no-watch)
            WATCH_LOG=0
            shift
            ;;
        --keep-config)
            KEEP_CONFIG=1
            shift
            ;;
        -h|--help)
            sed -n '2,8p' "$0"
            exit 0
            ;;
        *)
            echo "[ERROR] Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ ! -d "${MOD_SRC}" ]]; then
    echo "[ERROR] Mod source directory not found: ${MOD_SRC}" >&2
    exit 1
fi

# 严格匹配 Linux 大小写敏感路径探测 Steam 游戏安装目录
find_game_dir() {
    if [[ -n "${GAME_DIR_OVERRIDE}" ]]; then
        echo "${GAME_DIR_OVERRIDE}"
        return 0
    fi
    if [[ -n "${PUKEY_GAME_DIR:-}" && -d "${PUKEY_GAME_DIR}" ]]; then
        echo "${PUKEY_GAME_DIR}"
        return 0
    fi

    local candidates=(
        "${HOME}/.local/share/Steam"
        "${HOME}/.steam/steam"
        "${HOME}/.steam/debian-installation"
        "${HOME}/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    )

    # 解析 libraryfolders.vdf 中的额外 Steam 库路径
    local extra_libs=()
    for root in "${candidates[@]}"; do
        local vdf="${root}/steamapps/libraryfolders.vdf"
        if [[ -f "${vdf}" ]]; then
            while IFS= read -r libpath; do
                [[ -n "${libpath}" ]] && extra_libs+=("${libpath}")
            done < <(grep -oE '"path"[[:space:]]+"[^"]+"' "${vdf}" | sed -E 's/"path"[[:space:]]+"([^"]+)"/\1/' || true)
        fi
    done

    for lib in "${candidates[@]}" "${extra_libs[@]}"; do
        for folder in "PUKEY_GODDESS_SHOT_TRICK" "PUKEY GODDESS SHOT TRICK"; do
            local target="${lib}/steamapps/common/${folder}"
            if [[ -d "${target}" ]]; then
                echo "${target}"
                return 0
            fi
        done
    done

    return 1
}

GAME_DIR="$(find_game_dir || true)"
if [[ -z "${GAME_DIR}" || ! -d "${GAME_DIR}" ]]; then
    echo "[ERROR] 无法自动定位游戏目录 'PUKEY GODDESS SHOT TRICK'。" >&2
    echo "        请使用 --game-dir \"<SteamLibrary>/steamapps/common/PUKEY GODDESS SHOT TRICK\" 或设置环境变量 PUKEY_GAME_DIR。" >&2
    exit 1
fi

WIN64_DIR="${GAME_DIR}/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64"
UE4SS_DIR="${WIN64_DIR}/ue4ss"
MODS_DIR="${UE4SS_DIR}/Mods"
MOD_DST="${MODS_DIR}/${MOD_NAME}"
LOG_FILE="${UE4SS_DIR}/UE4SS.log"

if [[ ! -d "${WIN64_DIR}" ]]; then
    echo "[ERROR] Win64 目录不存在: ${WIN64_DIR}" >&2
    exit 1
fi

if [[ ! -d "${UE4SS_DIR}" ]]; then
    echo "[WARN] 未检测到 ue4ss 目录 (${UE4SS_DIR})，请确认已安装 RE-UE4SS (UE5.4+/5.8 实验版) 及 dwmapi.dll。" >&2
fi

# 检查 UE4SS-settings.ini 防崩溃配置约束
SETTINGS_INI="${UE4SS_DIR}/UE4SS-settings.ini"
if [[ -f "${SETTINGS_INI}" ]]; then
    if grep -qE '^[[:space:]]*ConsoleEnablerMod[[:space:]]*=[[:space:]]*1' "${SETTINGS_INI}" || \
       grep -qE '^[[:space:]]*CheatManagerEnablerMod[[:space:]]*=[[:space:]]*1' "${SETTINGS_INI}"; then
        echo "[WARN] 检测到 UE4SS-settings.ini 中 ConsoleEnablerMod 或 CheatManagerEnablerMod 为 1！" >&2
        echo "       请务必将其设为 0，否则会导致游戏启动崩溃。" >&2
    fi
fi

mkdir -p "${MOD_DST}"

echo "[INFO] 同步 Mod: ${MOD_SRC} -> ${MOD_DST}"
if command -v rsync >/dev/null 2>&1; then
    RSYNC_ARGS=(-av --delete)
    if [[ "${KEEP_CONFIG}" -eq 1 && -f "${MOD_DST}/party_config.json" ]]; then
        RSYNC_ARGS+=(--exclude="party_config.json")
        echo "[INFO] 保留现有 party_config.json"
    fi
    rsync "${RSYNC_ARGS[@]}" "${MOD_SRC}/" "${MOD_DST}/"
else
    TMP_CFG=""
    if [[ "${KEEP_CONFIG}" -eq 1 && -f "${MOD_DST}/party_config.json" ]]; then
        TMP_CFG="$(mktemp)"
        cp "${MOD_DST}/party_config.json" "${TMP_CFG}"
    fi
    rm -rf "${MOD_DST}"
    mkdir -p "${MOD_DST}"
    cp -r "${MOD_SRC}/." "${MOD_DST}/"
    if [[ -n "${TMP_CFG}" ]]; then
        mv "${TMP_CFG}" "${MOD_DST}/party_config.json"
        echo "[INFO] 已保留现有 party_config.json"
    fi
fi

echo "[OK] 部署完成: ${MOD_DST}"
echo "[TIP] 请确保 Steam 启动选项包含: WINEDLLOVERRIDES=\"dwmapi=n,b\" %command%"

if [[ "${WATCH_LOG}" -eq 1 ]]; then
    echo "[INFO] 正在等待并实时监控日志: ${LOG_FILE} (按 Ctrl+C 退出)"
    while [[ ! -f "${LOG_FILE}" ]]; do
        sleep 1
    done
    tail -n 40 -f "${LOG_FILE}"
fi
