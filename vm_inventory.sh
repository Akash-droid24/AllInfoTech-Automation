#!/bin/bash

echo "=============================================================="
echo " Proxmox VM Inventory Script"
echo " Host: $(hostname)"
echo " Date: $(date)"
echo "=============================================================="
echo ""

# Header
printf "%-6s %-22s %-10s %-10s %-14s %-8s %-30s\n" \
"VMID" "NAME" "STATUS" "MEM(MB)" "BOOTDISK(GB)" "PID" "TAGS"

echo "================================================================================================================="

# Read VM list safely
sudo qm list | awk 'NR>1' | while read -r VMID NAME STATUS MEM BOOTDISK PID; do

    echo "[DEBUG] --------------------------------------------------" >&2
    echo "[DEBUG] Processing VMID: $VMID ($NAME)" >&2

    # Fetch full config once
    VMCONF=$(qm config "$VMID" 2>/dev/null)

    # Try both tag formats
    TAGS=$(echo "$VMCONF" | awk -F': ' '/^tags:/ {print $2}')
    META_TAGS=$(echo "$VMCONF" | sed -n 's/.*ctags=\(.*\)/\1/p')

    if [[ -n "$META_TAGS" ]]; then
        TAGS="$META_TAGS"
        echo "[DEBUG] Tags found via meta: ctags" >&2
    elif [[ -n "$TAGS" ]]; then
        echo "[DEBUG] Tags found via tags field" >&2
    else
        TAGS="no-tags"
        echo "[DEBUG] No tags found for VMID $VMID" >&2
    fi

    # Print VM info
    printf "%-6s %-22s %-10s %-10s %-14s %-8s %-30s\n" \
    "$VMID" "$NAME" "$STATUS" "$MEM" "$BOOTDISK" "$PID" "$TAGS"

    # Separator after each VM
    echo "---------------------------------------------------------------------------------------------------------------"

done

echo ""
echo "=============================================================="
echo " VM Inventory completed successfully"
echo "=============================================================="