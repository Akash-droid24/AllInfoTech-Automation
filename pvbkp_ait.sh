#!/bin/bash

STORAGE="local"
COMPRESS="zstd"
MODE="snapshot"

# VMIDs to skip in default mode
SKIP_VMIDS=("101" "102")

# Local Proxmox backup directory
BACKUP_DIR="/var/lib/vz/dump"

# S3 destination
S3_DEST="s3://xcp-ng-bkp-ait-rpahwa/ait/"

# --------------------------------------------------
# Build skip regex (100|101)
# --------------------------------------------------
SKIP_REGEX=$(printf "|%s" "${SKIP_VMIDS[@]}")
SKIP_REGEX=${SKIP_REGEX:1}

# --------------------------------------------------
# VMID selection logic
# --------------------------------------------------
if [ "$#" -gt 0 ]; then
    VMIDS="$@"
    echo "🔹 Using VMIDs passed as arguments"
else
    VMIDS=$(qm list | awk -v skip="$SKIP_REGEX" '
        NR>1 && $3=="running" && $1 !~ "^(" skip ")$" {print $1}
    ')
    echo "🔹 No VMIDs passed, using default VM selection"
fi

echo "VMs selected for backup:"
echo "$VMIDS"
echo "----------------------------------"

# --------------------------------------------------
# Backup loop
# --------------------------------------------------
for VMID in $VMIDS; do
    echo "=================================="
    echo "Taking backup of VMID: $VMID"
    echo "Started at: $(date)"
    echo "=================================="

    vzdump "$VMID" \
        --storage "$STORAGE" \
        --compress "$COMPRESS" \
        --mode "$MODE" \
        --remove 0

    if [ $? -ne 0 ]; then
        echo "❌ Backup FAILED for VMID: $VMID"
        continue
    fi

    SRC_FILE=$(ls -t "$BACKUP_DIR"/vzdump-qemu-"$VMID"-*.zst 2>/dev/null | head -n 1)

    if [ -z "$SRC_FILE" ]; then
        echo "❌ Backup file not found for VMID: $VMID"
        continue
    fi

    DEST_FILE="$BACKUP_DIR/${VMID}.zst"

    mv "$SRC_FILE" "$DEST_FILE"

    echo "Uploading $DEST_FILE to S3..."
    s5cmd --stat cp "$DEST_FILE" "${S3_DEST}${VMID}.zst"

    if [ $? -eq 0 ]; then
        echo "✅ Upload successful. Deleting local backup: $DEST_FILE"
        rm -f "$DEST_FILE"
    else
        echo "❌ Upload FAILED for VMID: $VMID. Local file retained."
    fi

    echo "Finished at: $(date)"
    echo
done

echo "All backup jobs completed."