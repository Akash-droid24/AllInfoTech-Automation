#!/bin/bash

S3_BUCKET="s3://your-bucket-name/proxmox-backups"
LOCAL_DIR="/var/lib/vz/dump"
TARGET_STORAGE="local-lvm"

# Optional filters
VMID_FILTER_REGEX="^[0-9]+\.zst$"   # only VMID.zst files
SKIP_VMIDS="100"                    # space-separated if needed

mkdir -p "$LOCAL_DIR"

echo "Fetching VM backup list from S3..."
echo "-----------------------------------"

# Get list of VMID.zst files
VM_FILES=$(s5cmd ls "$S3_BUCKET/" | awk '{print $NF}' | grep -E "$VMID_FILTER_REGEX")

for FILE in $VM_FILES; do
    VMID=$(basename "$FILE" .zst)

    # Skip specific VMIDs
    if echo "$SKIP_VMIDS" | grep -qw "$VMID"; then
        echo "Skipping VMID $VMID"
        continue
    fi

    # Check if VM already exists
    if qm status "$VMID" &>/dev/null; then
        echo "⚠️ VMID $VMID already exists, skipping restore"
        continue
    fi

    echo "=================================="
    echo "Restoring VMID: $VMID"
    echo "Started at: $(date)"
    echo "=================================="

    LOCAL_FILE="$LOCAL_DIR/${VMID}.zst"

    echo "Downloading backup from S3..."
    s5cmd cp "$S3_BUCKET/${VMID}.zst" "$LOCAL_FILE"

    if [ $? -ne 0 ]; then
        echo "❌ Download failed for VMID $VMID"
        continue
    fi

    echo "Restoring VM in Proxmox..."
    qmrestore "$LOCAL_FILE" "$VMID" --storage "$TARGET_STORAGE" --unique 1

    if [ $? -eq 0 ]; then
        echo "✅ Restore successful for VMID $VMID"
        echo "Cleaning up local file"
        rm -f "$LOCAL_FILE"
    else
        echo "❌ Restore failed for VMID $VMID"
        echo "Local backup retained: $LOCAL_FILE"
    fi

    echo "Finished at: $(date)"
    echo
done

echo "All restore jobs completed."
