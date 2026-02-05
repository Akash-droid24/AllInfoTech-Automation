#!/bin/bash
set -e

############################
# COLORS & LOGGING
############################
GREEN="\e[32m"
RED="\e[31m"
BLUE="\e[34m"
YELLOW="\e[33m"
RESET="\e[0m"

log_info()    { echo -e "${BLUE}[INFO]${RESET} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${RESET} $1"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET} $1"; }
log_error()   { echo -e "${RED}[ERROR]${RESET} $1"; }

############################
# VM CONFIG
############################
VMID=700
VM_NAME="ait-ub-700"
STORAGE="local-lvm"
BRIDGE="vmbr0"
IMAGE="/var/lib/vz/template/iso/ubuntu-22.04-server-cloudimg-amd64.img"

VM_IP="157.250.197.229/29"
VM_GW="157.250.197.225"
DNS="8.8.8.8"

VM_USER="atikkiwal"
VM_PASSWORD="Rockingat*240"

############################
# N8N CONFIG
############################
N8N_USER="n8nadmin"
N8N_PASSWORD="StrongPassword123"
N8N_PORT=5678

############################
# CREATE VM
############################
log_info "Creating VM $VMID"

qm create $VMID \
  --name $VM_NAME \
  --memory 4096 \
  --cores 2 \
  --sockets 1 \
  --cpu host \
  --net0 virtio,bridge=$BRIDGE \
  --agent enabled=1,type=virtio \
  --scsihw virtio-scsi-single

qm importdisk $VMID $IMAGE $STORAGE

qm set $VMID \
  --scsi0 $STORAGE:vm-$VMID-disk-0 \
  --boot order=scsi0 \
  --ide2 $STORAGE:cloudinit \
  --serial0 socket \
  --vga serial0

############################
# RESIZE DISK TO 30GB
############################
qm resize $VMID scsi0 30G

############################
# NETWORK CONFIG
############################
qm set $VMID \
  --ipconfig0 ip=$VM_IP,gw=$VM_GW \
  --nameserver $DNS

############################
# CLOUD-INIT USER CONFIG
############################
SNIPPET_DIR="/var/lib/vz/snippets"
mkdir -p $SNIPPET_DIR

cat > $SNIPPET_DIR/$VMID-user.yml <<EOF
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
  - cloud-guest-utils

runcmd:
  - systemctl enable ssh
  - systemctl start ssh
  - systemctl enable qemu-guest-agent
  - systemctl restart qemu-guest-agent
  - growpart /dev/sda 1 || true
  - resize2fs /dev/sda1 || true
EOF

qm set $VMID --cicustom "user=local:snippets/$VMID-user.yml"

############################
# START VM
############################
qm start $VMID
log_info "Waiting for VM to boot..."

############################
# WAIT FOR QEMU AGENT
############################
for i in {1..40}; do
  if qm guest ping $VMID &>/dev/null; then
    log_success "QEMU Guest Agent responding"
    break
  fi
  sleep 5
done

############################
# SSH KNOWN HOSTS CLEANUP
############################
ssh-keygen -f /root/.ssh/known_hosts -R "157.250.197.229" >/dev/null 2>&1 || true

############################
# PROVISION VM
############################
log_info "Provisioning VM and deploying n8n..."

ssh -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    $VM_USER@157.250.197.229 <<EOF
set -e

############################
# CLOUD-INIT SAFE WAIT
############################
echo "⏳ Waiting for cloud-init to finish (success or error)..."
while true; do
  STATUS=\$(cloud-init status 2>/dev/null | awk '{print \$2}')
  if [[ "\$STATUS" == "done" || "\$STATUS" == "error" ]]; then
    echo "ℹ️ cloud-init finished with status: \$STATUS"
    break
  fi
  sleep 5
done

############################
# APT LOCK PROTECTION
############################
echo "🔒 Waiting for apt locks..."
while sudo fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do sleep 3; done
while sudo fuser /var/lib/apt/lists/lock >/dev/null 2>&1; do sleep 3; done

sudo dpkg --configure -a || true
sudo apt-get -f install -y || true
sudo apt-get update -y
sudo apt-get upgrade -y

############################
# DOCKER INSTALL
############################
if ! command -v docker >/dev/null; then
  curl -fsSL https://get.docker.com | sudo sh
fi

sudo systemctl enable --now docker

############################
# N8N SETUP
############################
sudo mkdir -p /home/$VM_USER/.n8n
sudo chown -R 1000:1000 /home/$VM_USER/.n8n
sudo chmod -R 755 /home/$VM_USER/.n8n

if sudo docker ps -a --format '{{.Names}}' | grep -q '^n8n$'; then
  sudo docker rm -f n8n
fi

sudo docker run -d \
  --name n8n \
  -p $N8N_PORT:5678 \
  -e N8N_HOST=157.250.197.229 \
  -e N8N_PORT=5678 \
  -e N8N_PROTOCOL=http \
  -e N8N_EDITOR_BASE_URL=http://157.250.197.229:$N8N_PORT \
  -e N8N_SECURE_COOKIE=false \
  -e N8N_BASIC_AUTH_ACTIVE=true \
  -e N8N_BASIC_AUTH_USER=$N8N_USER \
  -e N8N_BASIC_AUTH_PASSWORD=$N8N_PASSWORD \
  -v /home/$VM_USER/.n8n:/home/node/.n8n \
  --restart unless-stopped \
  n8nio/n8n
EOF

############################
# FINAL OUTPUT
############################
URL="http://157.250.197.229:$N8N_PORT"

echo -e "\n${GREEN}🎉 PROVISIONING COMPLETED SUCCESSFULLY${RESET}"
echo "--------------------------------------------------"
echo "🔹 VM SSH Access:"
echo "   ssh $VM_USER@157.250.197.229"
echo
echo "✅ N8N container launched successfully"
echo "🌐 Access N8N container from URL: $URL"
echo
echo "🔐 N8N Login Credentials:"
echo "   Username : $N8N_USER"
echo "   Password : $N8N_PASSWORD"
echo
echo "⚠️  Change n8n credentials for production use"
echo "--------------------------------------------------"
