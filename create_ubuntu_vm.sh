#!/bin/bash
set -e

### CONFIG ###
VMID=700
VM_NAME="ubuntu-cloud-static"
STORAGE="local-lvm"
BRIDGE="vmbr0"
IMAGE="/var/lib/vz/template/iso/ubuntu-22.04-server-cloudimg-amd64.img"

VM_IP="157.250.197.229/29"
VM_GW="157.250.197.225"
DNS="8.8.8.8"

VM_USER="atikkiwal"
VM_PASSWORD="Rockingat*240"

echo "🚀 Creating VM $VMID"

### CREATE VM ###
sudo qm create $VMID \
  --name $VM_NAME \
  --memory 4096 \
  --cores 2 \
  --sockets 1 \
  --cpu host \
  --net0 virtio,bridge=$BRIDGE \
  --agent enabled=1 \
  --scsihw virtio-scsi-single

### IMPORT DISK ###
sudo qm importdisk $VMID $IMAGE $STORAGE

sudo qm set $VMID \
  --scsi0 $STORAGE:vm-$VMID-disk-0 \
  --boot order=scsi0 \
  --ide2 $STORAGE:cloudinit \
  --serial0 socket \
  --vga serial0

### STATIC NETWORK ###
sudo qm set $VMID \
  --ipconfig0 ip=$VM_IP,gw=$VM_GW \
  --nameserver $DNS

### CLOUD-INIT USER ###
SNIPPET_DIR="/var/lib/vz/snippets"
sudo mkdir -p $SNIPPET_DIR

sudo tee $SNIPPET_DIR/$VMID-user.yml > /dev/null <<EOF
#cloud-config
users:
  - name: $VM_USER
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    lock_passwd: false

ssh_pwauth: true
disable_root: true

chpasswd:
  list: |
    $VM_USER:$VM_PASSWORD
  expire: false

packages:
  - openssh-server
  - qemu-guest-agent

runcmd:
  - systemctl enable ssh
  - systemctl start ssh
  - systemctl enable qemu-guest-agent
  - systemctl start qemu-guest-agent
EOF

sudo qm set $VMID --cicustom "user=local:snippets/$VMID-user.yml"

### START VM ###
sudo qm start $VMID

echo "⏳ Waiting for VM IP via guest-agent..."

### WAIT FOR IP ###
for i in {1..30}; do
  IP=$(sudo qm guest cmd $VMID network-get-interfaces 2>/dev/null \
    | grep -oE '157\.250\.197\.[0-9]+' | head -n 1 || true)

  if [ -n "$IP" ]; then
    echo "✅ VM READY"
    echo "📡 IP: $IP"
    echo "🔐 SSH: ssh $VM_USER@$IP"
    exit 0
  fi
  sleep 5
done

echo "⚠️ VM is running. If IP not shown yet:"
echo "Proxmox UI → VM → Summary"