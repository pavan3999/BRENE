#!/bin/bash
# shellcheck disable=SC2154
MODDIR=${0%/*}
KSU_BIN=/data/adb/ksud
KSU_MODULES_DIR=/data/adb/modules
SUSFS_BIN=/data/adb/ksu/bin/susfs
PERSISTENT_DIR=/data/adb/brene
mkdir -p "${PERSISTENT_DIR}" "${PERSISTENT_DIR}/fake_files"
DEST_BIN_DIR=/data/adb/ksu/bin
CUSTOM_ROM_NAMES="lineage|infinity|evolution|crdroid|mistos|axion|pixelos|rising|lunaris|halcyon|havoc|alphadroid|bliss|calyx|derpfest|graphene|lmodroid|lumine|matrixx|clover|yaap|aospa"

# Load utils
[[ -e "${MODDIR}/utils.sh" ]] && source "${MODDIR}/utils.sh"
# post-fs-data.sh tags a 1970/unknown boot header with the boot id; now that the
# clock is usually set, fix that one line in place instead of leaving a 1970 date.
_brene_boot_ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || true)"
_brene_boot_bid="$(cut -c1-8 /proc/sys/kernel/random/boot_id 2>/dev/null)"
case "${_brene_boot_ts%%-*}" in
  [0-9][0-9][0-9][0-9]) [[ "${_brene_boot_ts%%-*}" -ge 2024 ]] || _brene_boot_ts="" ;;
  *) _brene_boot_ts="" ;;
esac
if [[ -n "${_brene_boot_ts}" && -n "${_brene_boot_bid}" ]]; then
  sed -i "s/^=== BRENE boot .* \[${_brene_boot_bid}\] ===$/=== BRENE boot ${_brene_boot_ts} ===/" "${PERSISTENT_DIR}/log.txt" "${PERSISTENT_DIR}/logs.txt" 2>/dev/null || true
fi
unset _brene_boot_ts _brene_boot_bid
# Load config (allowlist parser; never source untrusted file)
# POSIX sh compatible (BusyBox ash, mksh, bash, dash) - KernelSU runs boot
# scripts in BusyBox ash, so no bashisms here (no [[, no printf -v, no ${v:1:-1}).
if [ -e "${PERSISTENT_DIR}/config.sh" ]; then
  while IFS='=' read -r k v || [ -n "$k" ]; do
    # Strip CR (handle CRLF-edited files)
    k=$(printf '%s' "$k" | tr -d '\r')
    v=$(printf '%s' "$v" | tr -d '\r')
    # Trim spaces around the pair: a hand-edited "key = value" line must not be
    # dropped by the allowlist below (it strips anything outside [A-Za-z0-9_]).
    k=${k#"${k%%[![:space:]]*}"}; k=${k%"${k##*[![:space:]]}"}
    v=${v#"${v%%[![:space:]]*}"}; v=${v%"${v##*[![:space:]]}"}
    # Strip one pair of surrounding single or double quotes
    case "$v" in
      \'*\'|\"*\")
        v=${v#?}
        v=${v%?}
        ;;
    esac
    # Allowlist: key must be config_ + [A-Za-z0-9_] only
    case "$k" in
      config_*) ;;
      *) continue ;;
    esac
    case "$k" in
      *[!A-Za-z0-9_]* ) continue ;;
    esac
    # shellcheck disable=SC2034 # config_* values are consumed across module scripts
    # Assign without eval (safe in BusyBox ash, dash, mksh, bash):
    # a plain quoted 'name="$v"' assignment does no word splitting or
    # globbing and never re-executes the value, so '$(...)', backticks
    # and ';' inside $v stay inert. The key is already allowlisted to
    # config_[A-Za-z0-9_]; dispatch on the name explicitly so that no
    # dynamic variable name (and no eval) is needed. When adding a new
    # config_ key, extend this list.
    case "$k" in
      config_brene_logs) config_brene_logs="$v" ;;
      config_custom_uname_kernel_release) config_custom_uname_kernel_release="$v" ;;
      config_custom_uname_kernel_version) config_custom_uname_kernel_version="$v" ;;
      config_custom_spoof_uname) config_custom_spoof_uname="$v" ;;
      config_developer_options) config_developer_options="$v" ;;
      config_disable_child_process_restrictions) config_disable_child_process_restrictions="$v" ;;
      config_enable_avc_log_spoofing) config_enable_avc_log_spoofing="$v" ;;
      config_enable_log) config_enable_log="$v" ;;
      config_fix_data_local_tmp_inconsistencies) config_fix_data_local_tmp_inconsistencies="$v" ;;
      config_hide_addon_d) config_hide_addon_d="$v" ;;
      config_hide_custom_recovery) config_hide_custom_recovery="$v" ;;
      config_hide_custom_rom_paths) config_hide_custom_rom_paths="$v" ;;
      config_hide_custom_rom_paths_2) config_hide_custom_rom_paths_2="$v" ;;
      config_hide_framework_res_apk) config_hide_framework_res_apk="$v" ;;
      config_hide_gapps) config_hide_gapps="$v" ;;
      config_hide_oem_unlocking_toggle) config_hide_oem_unlocking_toggle="$v" ;;
      config_hide_vector_injection) config_hide_vector_injection="$v" ;;
      config_hide_all_apps_with_uid_10000_and_above) config_hide_all_apps_with_uid_10000_and_above="$v" ;;
      config_hide_injections) config_hide_injections="$v" ;;
      config_hide_ksu_directories) config_hide_ksu_directories="$v" ;;
      config_hide_third_party_apps) config_hide_third_party_apps="$v" ;;
      config_hide_lineage_strings) config_hide_lineage_strings="$v" ;;
      config_hide_sus_mnts_for_non_su_procs) config_hide_sus_mnts_for_non_su_procs="$v" ;;
      config_hide_suspicious_pty) config_hide_suspicious_pty="$v" ;;
      config_kernel_umount) config_kernel_umount="$v" ;;
      config_paths_hiding__data_local_tmp) config_paths_hiding__data_local_tmp="$v" ;;
      config_paths_hiding__non_standard_sdcard) config_paths_hiding__non_standard_sdcard="$v" ;;
      config_paths_hiding__non_standard_sdcard_android) config_paths_hiding__non_standard_sdcard_android="$v" ;;
      config_paths_hiding__sdcard_android_data_media_obb) config_paths_hiding__sdcard_android_data_media_obb="$v" ;;
      config_paths_hiding__user_ca_certs) config_paths_hiding__user_ca_certs="$v" ;;
      config_pif_props) config_pif_props="$v" ;;
      config_rom_props) config_rom_props="$v" ;;
      config_saturation) config_saturation="$v" ;;
      config_selinux_hide) config_selinux_hide="$v" ;;
      config_show_refresh_rate) config_show_refresh_rate="$v" ;;
      config_shrink_buffer_size) config_shrink_buffer_size="$v" ;;
      config_spoof_cmdline_or_bootconfig) config_spoof_cmdline_or_bootconfig="$v" ;;
      config_spoof_date_properties) config_spoof_date_properties="$v" ;;
      config_spoof_fingerprint_properties) config_spoof_fingerprint_properties="$v" ;;
      config_spoof_hosts) config_spoof_hosts="$v" ;;
      config_spoof_libstagefright) config_spoof_libstagefright="$v" ;;
      config_spoof_os_patch_level_property) config_spoof_os_patch_level_property="$v" ;;
      config_spoof_os_security_patch_level_property) config_spoof_os_security_patch_level_property="$v" ;;
      config_spoof_system_properties) config_spoof_system_properties="$v" ;;
      config_spoof_utc_properties) config_spoof_utc_properties="$v" ;;
      config_spoof_vendor_security_patch_level_property) config_spoof_vendor_security_patch_level_property="$v" ;;
      config_su_compat) config_su_compat="$v" ;;
      config_umount_suspicious_mounts) config_umount_suspicious_mounts="$v" ;;
      config_spoof_uname) config_spoof_uname="$v" ;;
      config_usb_debugging) config_usb_debugging="$v" ;;
      config_spoof_verified_boot_hash) config_spoof_verified_boot_hash="$v" ;;
      config_wireless_debugging) config_wireless_debugging="$v" ;;
      *) continue ;; # unknown config_ key: ignore
    esac
  done < "${PERSISTENT_DIR}/config.sh"
fi

# Update Description
# Fail-loud like customize.sh: only v2* counts as healthy; missing/mismatch -> honest ❌ (no exit, boot never blocked)
# Both branches carry the same detail level (kernel + susfs ver/variant + features); empty probes fall back to missing/unknown.
susfs_ver=$(${SUSFS_BIN} show version 2>/dev/null || true)
susfs_variant=$(${SUSFS_BIN} show variant 2>/dev/null || true)
susfs_features_number=$(${SUSFS_BIN} show enabled_features 2>/dev/null | wc -l)
susfs_total_features=10
kernel_version=$(cat /proc/version 2>/dev/null | awk '{print $3}' | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+')
kernel_version=${kernel_version:-unknown}
susfs_ver=${susfs_ver:-missing}
susfs_variant=${susfs_variant:-unknown}
description="A SuSFS/KernelSU module for SuSFS patched kernels"
if [[ "${susfs_ver}" == "v2"* ]]; then
	${KSU_BIN} module config set override.description "[Module Status: ✅ | Kernel: ${kernel_version} | SuSFS Patches: ✅ ${susfs_ver} (${susfs_variant}) | SuSFS Features: ${susfs_features_number}/${susfs_total_features}] ${description}" 2>/dev/null || true
else
	${KSU_BIN} module config set override.description "[Module Status: ❌ | Kernel: ${kernel_version} | SuSFS Patches: ❌ ${susfs_ver} (${susfs_variant}) | SuSFS Features: ${susfs_features_number}/${susfs_total_features}] ${description}" 2>/dev/null || true
fi

# SU Compat (fail-safe: ksud absence/rejection never blocks boot)
if [[ "${config_su_compat}" == "1" ]]; then
	${KSU_BIN} feature set su_compat 1 2>/dev/null || true
elif [[ "${config_su_compat}" == "0" ]]; then
	${KSU_BIN} feature set su_compat 0 2>/dev/null || true
fi

# Kernel Umount
if [[ "${config_kernel_umount}" == "1" ]]; then
	${KSU_BIN} feature set kernel_umount 1 2>/dev/null || true
elif [[ "${config_kernel_umount}" == "0" ]]; then
	${KSU_BIN} feature set kernel_umount 0 2>/dev/null || true
fi

# Hide SELinux modification
if [[ "${config_selinux_hide}" == "1" ]]; then
	${KSU_BIN} feature set selinux_hide 1 2>/dev/null || true
elif [[ "${config_selinux_hide}" == "0" ]]; then
	${KSU_BIN} feature set selinux_hide 0 2>/dev/null || true
fi

${KSU_BIN} feature save 2>/dev/null || true

# Developer Options
if [[ "${config_developer_options}" == "1" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global development_settings_enabled 1
elif [[ "${config_developer_options}" == "0" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global development_settings_enabled 0
fi

# USB Debugging
if [[ "${config_usb_debugging}" == "1" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global adb_enabled 1
elif [[ "${config_usb_debugging}" == "0" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global adb_enabled 0
fi

# Wireless Debugging
if [[ "${config_wireless_debugging}" == "1" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global adb_wifi_enabled 1
elif [[ "${config_wireless_debugging}" == "0" ]]; then
	command -v settings >/dev/null 2>&1 && settings put global adb_wifi_enabled 0
fi

# Disable Child Process Restrictions
if [[ "${config_disable_child_process_restrictions}" == "1" ]]; then
        # No -p (--persistent): upstream e6bcf86 removed it because a persistent
        # resetprop broke this override on some devices.
        resetprop -n persist.sys.fflag.override.settings_enable_monitor_phantom_procs false 2>/dev/null || true
fi

# Spoof /system/lib64/libstagefright.so
if [[ "${config_spoof_libstagefright}" == "1" ]]; then
        if [[ "${config_brene_logs}" == "1" ]]; then
                brene_log ""
                brene_log "########################"
                brene_log "Spoof libstagefright"
                brene_log "########################"
        fi
        path=/system/lib64/libstagefright.so
        safe="$(printf '%s' "${path}" | tr '/' '_')"
        fake_file_path="${PERSISTENT_DIR}/fake_files/${safe}"
        busybox chcon --reference="${path}" "${PERSISTENT_DIR}/fake_files" 2>/dev/null || true
        [ -L "${fake_file_path}" ] && rm -f -- "${fake_file_path}"
        [[ ! -f "${fake_file_path}" ]] && {
                touch "${fake_file_path}"
        }

        brene_clone_perm "${fake_file_path}" "${path}" || true

        brene_open_redirect "${path}" "${fake_file_path}" '3' || true
fi

# Hide LineageOS Strings
if [[ "${config_hide_lineage_strings}" == "1" ]]; then
	if [[ "${config_brene_logs}" == "1" ]]; then
		brene_log ""
		brene_log "########################"
		brene_log "Hide LineageOS Strings"
		brene_log "########################"
	fi
	brene_find /system /system_ext /vendor /product \( -iname "*sepolicy.cil" -o -iname "*file_contexts" \) -print0 | while IFS= read -r -d '' path; do
		safe="$(printf '%s' "$path" | tr '/' '_')"
		fake_file_path="${PERSISTENT_DIR}/fake_files/${safe}"
		busybox chcon --reference="${path}" "${PERSISTENT_DIR}/fake_files" 2>/dev/null || true
		[ -L "${fake_file_path}" ] && rm -f -- "${fake_file_path}"
                if [[ ! -f "${fake_file_path}" ]]; then
                        cp "${path}" "${fake_file_path}" || continue
                        sed -i "s/lineage//g" "${fake_file_path}"
                fi

                brene_clone_perm "${fake_file_path}" "${path}" || true
		brene_open_redirect "${path}" "${fake_file_path}" '3' || true
	done

	brene_find /system_ext/etc/permissions -maxdepth 1 -iname "Updater.xml" -print0 | while IFS= read -r -d '' path; do
		[ -e "${path}" ] || continue
		safe="$(printf '%s' "${path}" | tr '/' '_')"
			fake_file_path="${PERSISTENT_DIR}/fake_files/${safe}"
			busybox chcon --reference="${path}" "${PERSISTENT_DIR}/fake_files" 2>/dev/null || true
			[ -L "${fake_file_path}" ] && rm -f -- "${fake_file_path}"
			if [[ ! -f "${fake_file_path}" ]]; then
				cp "${path}" "${fake_file_path}" || continue
				sed -i "s/lineage//g" "${fake_file_path}"
			fi

			brene_clone_perm "${fake_file_path}" "${path}" || true
			brene_open_redirect "${path}" "${fake_file_path}" '3' || true
	done
fi

# Hide LineageOS Strings in RC files
if [[ "${config_hide_lineage_strings}" == "1" ]]; then
        if [[ "${config_brene_logs}" == "1" ]]; then
                brene_log ""
                brene_log "########################"
                brene_log "Hide LineageOS Strings (RC)"
                brene_log "########################"
        fi
        brene_find /system /system_ext /vendor /product -iname "*.rc" -print0 | while IFS= read -r -d '' path; do
                if grep -iq "lineage" "${path}"; then
                        safe="$(printf '%s' "$path" | tr '/' '_')"
                        fake_file_path="${PERSISTENT_DIR}/fake_files/${safe}"

                        [[ ! -d "${PERSISTENT_DIR}/fake_files" ]] && mkdir -p "${PERSISTENT_DIR}/fake_files"
                        busybox chcon --reference="${path}" "${PERSISTENT_DIR}/fake_files" 2>/dev/null || true
                        [ -L "${fake_file_path}" ] && rm -f -- "${fake_file_path}"
                        if [[ ! -f "${fake_file_path}" ]]; then
                                cp "${path}" "${fake_file_path}" || continue
                                sed -i "s/lineage//g" "${fake_file_path}"
                        fi

                        brene_clone_perm "${fake_file_path}" "${path}" || true
                        brene_open_redirect "${path}" "${fake_file_path}" '3' || true
                fi
        done
fi

# Max Saturation
if [[ "${config_saturation}" == "1" ]]; then
	command -v service >/dev/null 2>&1 && service call SurfaceFlinger 1022 f 2.0
fi
# Show Refresh Rate
if [[ "${config_show_refresh_rate}" == "1" ]]; then
    command -v service >/dev/null 2>&1 && service call SurfaceFlinger 1034 i32 1
fi

# Set logcat and logd buffer to 64K
# Smaller ring buffers cut CPU overhead and battery drain. No -p: upstream
# e6bcf86 dropped it because a persistent resetprop made the override revert
# after reboot on some devices.
if [[ "${config_shrink_buffer_size}" == "1" ]]; then
    command -v logcat >/dev/null 2>&1 && logcat -G 64K 2>/dev/null || true
fi

# Hide OEM unlocking toggle
if [[ "${config_hide_oem_unlocking_toggle}" == "1" ]]; then
    if_prop_exits_resetprop_n "ro.oem_unlock_supported" "0"
fi

# Hide Vector Injection (Xposed Framework)
if [[ "${config_hide_vector_injection}" == "1" ]]; then
    ${SUSFS_BIN} add_sus_map "/data/adb/modules/zygisk_vector/zygisk/arm64-v8a.so" || true
    ${SUSFS_BIN} add_sus_map "/data/adb/modules/zygisk_vector/zygisk/armeabi-v7a.so" || true
fi


# Run post-boot stage
sh "${MODDIR}/post-boot.sh" &

if [[ "${config_brene_logs}" == "1" ]]; then
	echo "boot-completed.sh ✅" >> "${PERSISTENT_DIR}/log.txt"
fi
