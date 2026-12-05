#!/system/bin/sh
# tmp_inode_swap.sh - give /data/local/tmp a low inode by exchanging it with an
# empty directory on the same filesystem.
#
# Why this exists: susfs add_sus_kstat_statically is accepted (rc=0) from a
# boot-script context and never applied on some ROMs, while the identical call
# from an interactive root shell works. A directory rename goes through no
# kernel interface and has no registration for anything to drop, so the
# caller's context does not matter.
#
# The exchange is three plain renames rather than RENAME_EXCHANGE: Android's
# toybox mv has no -x on this platform, and three renames of same-filesystem
# directories are equally cheap. They are not atomic, so every step rolls back.
#
# Technique adopted from Inode-Hijacker v2.3.1 by YiJieqwq (MIT licence)
# https://github.com/YiJieqwq/Inode-Hijacker
#
# Usage: sh tmp_inode_swap.sh [target] [max_inode]
#   target    directory to renumber          (default /data/local/tmp)
#   max_inode highest acceptable inode       (default 10000)
#
# Exits 0 when the target already has an acceptable inode or the swap
# succeeded, 1 when it could not be done.

TARGET="${1:-/data/local/tmp}"
MAX_INODE="${2:-10000}"
PERSISTENT_DIR=/data/adb/brene

log() {
	[ -d "${PERSISTENT_DIR}" ] || return 0
	printf '%s\n' "[inode_swap] $*" >> "${PERSISTENT_DIR}/logs.txt" 2>/dev/null || true
}

die() { log "ABORT: $*"; exit 1; }

[ -d "${TARGET}" ] || die "${TARGET} is not a directory"
[ -L "${TARGET}" ] && die "${TARGET} is a symlink"

CUR_INO=$(stat -c '%i' "${TARGET}" 2>/dev/null)
case "${CUR_INO}" in ''|*[!0-9]*) die "cannot read the inode of ${TARGET}" ;; esac
[ "${CUR_INO}" -le "${MAX_INODE}" ] && { log "${TARGET} already ino=${CUR_INO}, nothing to do"; exit 0; }

TARGET_DEV=$(stat -c '%d' "${TARGET}" 2>/dev/null)
TARGET_MODE=$(stat -c '%a' "${TARGET}" 2>/dev/null)
TARGET_UID=$(stat -c '%u' "${TARGET}" 2>/dev/null)
TARGET_GID=$(stat -c '%g' "${TARGET}" 2>/dev/null)
TARGET_CTX=$(ls -Zd "${TARGET}" 2>/dev/null | awk '{print $1}')
TARGET_ENTRIES=$(ls -A "${TARGET}" 2>/dev/null | wc -l)

# Pick a donor: same filesystem, empty, not the target or its parent/child,
# inode below the threshold and below the current one. Anything a boot stage
# or an OEM service is likely to own is refused outright.
DONOR=""; BEST_INO=""
for dir in /data/*/; do
	dir="${dir%/}"
	[ -d "${dir}" ] || continue
	[ -L "${dir}" ] && continue
	[ "${dir}" = "${TARGET}" ] && continue
	case "${dir}" in "${TARGET}"/*) continue ;; esac
	case "${TARGET}" in "${dir}"/*) continue ;; esac
	case "${dir}" in
		/data/adb|/data/app|/data/data|/data/system|/data/misc|/data/vendor|/data/tombstones|/data/anr|/data/dalvik-cache|/data/media|/data/local|/data/drm|/data/keystore|/data/backup|/data/bootchart|/data/cache|/data/ota|/data/ota_package|/data/resource-cache|/data/ss|/data/user|/data/user_de|/data/property|/data/nfc|/data/rollback|/data/rollback-observer|/data/server_configurable_flags|/data/apex|/data/preloads|/data/toolbox)
			continue ;;
	esac
	_dev=$(stat -c '%d' "${dir}" 2>/dev/null) || continue
	[ "${_dev}" = "${TARGET_DEV}" ] || continue
	# A mountpoint has a different device from its own parent.
	_pdev=$(stat -c '%d' "$(dirname "${dir}")" 2>/dev/null)
	[ "${_dev}" = "${_pdev}" ] || continue
	_ino=$(stat -c '%i' "${dir}" 2>/dev/null) || continue
	case "${_ino}" in ''|*[!0-9]*) continue ;; esac
	[ "${_ino}" -le "${MAX_INODE}" ] || continue
	[ "${_ino}" -lt "${CUR_INO}" ] || continue
	[ -z "$(ls -A "${dir}" 2>/dev/null)" ] || continue
	# Lowest inode wins: the further below the heuristic threshold the better.
	if [ -z "${BEST_INO}" ] || [ "${_ino}" -lt "${BEST_INO}" ]; then
		BEST_INO="${_ino}"
		DONOR="${dir}"
	fi
done

[ -n "${DONOR}" ] || die "no empty directory under /data with inode <= ${MAX_INODE} on dev ${TARGET_DEV}"
DONOR_INO="${BEST_INO}"

DONOR_MODE=$(stat -c '%a' "${DONOR}" 2>/dev/null)
DONOR_UID=$(stat -c '%u' "${DONOR}" 2>/dev/null)
DONOR_GID=$(stat -c '%g' "${DONOR}" 2>/dev/null)
DONOR_CTX=$(ls -Zd "${DONOR}" 2>/dev/null | awk '{print $1}')

log "swapping ${TARGET} (ino=${CUR_INO}) with ${DONOR} (ino=${DONOR_INO})"

# Re-check the donor immediately before touching anything: the log write above
# happens first, and a donor that gained a file since the scan would leave that
# file under the target path afterwards.
[ -z "$(ls -A "${DONOR}" 2>/dev/null)" ] || die "donor ${DONOR} is no longer empty"

# Transaction directory on the same filesystem, outside both paths.
TX=$(mktemp -d /data/.brene_inode_swap.XXXXXX 2>/dev/null) || die "cannot create a transaction directory"
chmod 700 "${TX}" 2>/dev/null

restore_children() {
	for back in "${TX}"/* "${TX}"/.[!.]* "${TX}"/..?*; do
		[ -e "${back}" ] || [ -L "${back}" ] || continue
		mv "${back}" "${TARGET}/" 2>/dev/null
	done
}

# 1. Move the target's children aside. They follow the inode, so they have to
#    be out of the way before the swap or they would end up under the donor.
for entry in "${TARGET}"/* "${TARGET}"/.[!.]* "${TARGET}"/..?*; do
	[ -e "${entry}" ] || [ -L "${entry}" ] || continue
	if ! mv "${entry}" "${TX}/" 2>/dev/null; then
		restore_children
		rm -rf "${TX}" 2>/dev/null
		die "could not move ${entry} aside"
	fi
done

# 2. Three renames, because toybox mv has no -x (RENAME_EXCHANGE) here.
SPARE="${TARGET}.brene_swap"
rmdir "${SPARE}" 2>/dev/null
if ! mv "${TARGET}" "${SPARE}" 2>/dev/null; then
	restore_children; rm -rf "${TX}" 2>/dev/null
	die "rename step 1 failed (${TARGET} -> ${SPARE})"
fi
# If the target path still exists here, something recreated it and the next mv
# would move the donor inside it instead of replacing it.
if [ -e "${TARGET}" ]; then
	mv "${SPARE}" "${TARGET}" 2>/dev/null
	restore_children; rm -rf "${TX}" 2>/dev/null
	die "${TARGET} reappeared after being moved aside, rolled back"
fi
if ! mv "${DONOR}" "${TARGET}" 2>/dev/null; then
	mv "${SPARE}" "${TARGET}" 2>/dev/null
	restore_children; rm -rf "${TX}" 2>/dev/null
	die "rename step 2 failed (${DONOR} -> ${TARGET}), rolled back"
fi
if ! mv "${SPARE}" "${DONOR}" 2>/dev/null; then
	mv "${TARGET}" "${DONOR}" 2>/dev/null
	mv "${SPARE}" "${TARGET}" 2>/dev/null
	restore_children; rm -rf "${TX}" 2>/dev/null
	die "rename step 3 failed (${SPARE} -> ${DONOR}), rolled back"
fi

# 3. Put the children back. The target now carries the donor's inode.
restore_children
rmdir "${TX}" 2>/dev/null || rm -rf "${TX}" 2>/dev/null

# 4. Both directories now carry the other's metadata: restore each side.
chmod "${TARGET_MODE}" "${TARGET}" 2>/dev/null
chown "${TARGET_UID}:${TARGET_GID}" "${TARGET}" 2>/dev/null
[ -n "${TARGET_CTX}" ] && chcon "${TARGET_CTX}" "${TARGET}" 2>/dev/null
chmod "${DONOR_MODE}" "${DONOR}" 2>/dev/null
chown "${DONOR_UID}:${DONOR_GID}" "${DONOR}" 2>/dev/null
[ -n "${DONOR_CTX}" ] && chcon "${DONOR_CTX}" "${DONOR}" 2>/dev/null

# 5. Verify. Anything unexpected is reported rather than silently accepted.
NEW_INO=$(stat -c '%i' "${TARGET}" 2>/dev/null)
NEW_ENTRIES=$(ls -A "${TARGET}" 2>/dev/null | wc -l)
if [ "${NEW_INO}" = "${DONOR_INO}" ] && [ "${NEW_ENTRIES}" = "${TARGET_ENTRIES}" ]; then
	log "OK: ${TARGET} ino ${CUR_INO} -> ${NEW_INO}, ${NEW_ENTRIES} entries preserved; ${DONOR} now carries ${CUR_INO}"
	exit 0
fi
log "MISMATCH: ${TARGET} ino=${NEW_INO} entries=${NEW_ENTRIES} (expected ino=${DONOR_INO} entries=${TARGET_ENTRIES})"
exit 1
