#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Использование: sudo bash install-antizapret-awg2.sh [--no-bot]

На чистом сервере устанавливает AntiZapret-VPN и перезагружает сервер.
После перезагрузки запустите ту же команду снова, чтобы добавить AmneziaWG 2.0.
На сервере с AntiZapret-VPN сразу предлагает настройки AmneziaWG 2.0.
--no-bot пропускает предложение установить Telegram-бота.
Рассчитано на Ubuntu 24.04+ и Debian 13+.
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    ""|--no-bot) ;;
    *) usage >&2; exit 2 ;;
esac
if (( $# > 1 )); then
    usage >&2
    exit 2
fi

fail() {
    printf 'Ошибка: %s\n' "$*" >&2
    exit 1
}

[[ "$(id -u)" == 0 ]] || fail 'Запустите установщик с sudo или под root.'

exec 9>/run/lock/install-antizapret-awg2.lock
flock -n 9 || fail 'Установщик уже запущен.'

base_dir=/root/antizapret
layer_state=/etc/amnezia/amneziawg/services.env
state_dir=/var/lib/antizapret-awg2-installer
pending_reboot="$state_dir/base-boot-id"
boot_id="$(cat /proc/sys/kernel/random/boot_id)"
base_url=https://raw.githubusercontent.com/GubernievS/AntiZapret-VPN/main/setup.sh
layer_repo=https://github.com/blindtechnique/az-awg2.git

if [[ -f "$pending_reboot" && "$(<"$pending_reboot")" == "$boot_id" ]]; then
    fail 'Дождитесь перезагрузки сервера после установки AntiZapret-VPN и повторите команду.'
fi

if [[ -f "$base_dir/client.sh" && -f "$base_dir/up.sh" ]]; then
    if [[ -f "$layer_state" ]] &&
        systemctl is-active --quiet awg-quick@antizapret-awg &&
        systemctl is-active --quiet awg-quick@vpn-awg; then
        rm -f -- "$pending_reboot"
        printf '%s\n' 'AntiZapret-VPN и оба интерфейса AmneziaWG 2.0 уже работают.'
        exit 0
    fi

    command -v git >/dev/null || fail 'Для установки дополнения нужен git.'
    work_dir="$(mktemp -d)"
    trap 'rm -rf -- "$work_dir"' EXIT
    git clone --depth 1 --branch main "$layer_repo" "$work_dir/az-awg2"
    AWG_NO_BOOTSTRAP=1 bash "$work_dir/az-awg2/install.sh" "$@"
    if ! systemctl is-active --quiet awg-quick@antizapret-awg ||
        ! systemctl is-active --quiet awg-quick@vpn-awg; then
        fail 'Проверьте состояние awg-quick@antizapret-awg и awg-quick@vpn-awg.'
    fi
    rm -f -- "$pending_reboot"
    exit 0
fi

if [[ -e "$base_dir/client.sh" || -e "$base_dir/up.sh" || -e "$layer_state" ]]; then
    fail 'Обнаружена неполная установка. Проверьте базовый AntiZapret-VPN перед продолжением.'
fi

[[ -t 0 ]] || fail 'Для первичной установки нужен интерактивный SSH-терминал.'
work_dir="$(mktemp -d)"
trap 'rm -rf -- "$work_dir"' EXIT
if command -v curl >/dev/null; then
    curl --fail --silent --show-error --location "$base_url" -o "$work_dir/setup.sh"
else
    wget --no-hsts --inet4-only -O "$work_dir/setup.sh" "$base_url"
fi
bash -n "$work_dir/setup.sh"

printf '%s\n' 'Установщик AntiZapret-VPN перезагрузит сервер. После перезагрузки запустите ту же команду.'
install -d -m 0700 "$state_dir"
printf '%s\n' "$boot_id" > "$pending_reboot"
if bash "$work_dir/setup.sh"; then
    exit 0
else
    status=$?
    rm -f -- "$pending_reboot"
    exit "$status"
fi
