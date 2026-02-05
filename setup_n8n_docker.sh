#!/bin/bash
set -e

### ===== COLORS ===== ###
GREEN="\e[32m"
RED="\e[31m"
BLUE="\e[34m"
YELLOW="\e[33m"
RESET="\e[0m"

log_info()    { echo -e "${BLUE}[INFO]${RESET} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${RESET} $1"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET} $1"; }
log_error()   { echo -e "${RED}[ERROR]${RESET} $1"; }

### ===== DISK CHECK ===== ###
log_info "Checking available disk space..."
FREE_GB=$(df -BG / | awk 'NR==2 {gsub("G","",$4); print $4}')

if [ "$FREE_GB" -lt 6 ]; then
  log_error "Insufficient disk space: ${FREE_GB}GB available"
  log_error "Minimum 6GB required"
  exit 1
fi
log_success "Disk space OK: ${FREE_GB}GB free"

### ===== FIX APT STATE ===== ###
log_info "Fixing broken packages (if any)..."
sudo dpkg --configure -a || true
sudo apt-get -f install -y || true

### ===== QEMU GUEST AGENT ===== ###
log_info "Checking QEMU Guest Agent..."
if ! systemctl is-active --quiet qemu-guest-agent; then
  sudo apt-get update -y
  sudo apt-get install -y qemu-guest-agent
  sudo systemctl enable --now qemu-guest-agent
fi
log_success "QEMU Guest Agent is running"

### ===== SYSTEM UPDATE ===== ###
log_info "Updating system..."
sudo apt-get update -y
sudo apt-get upgrade -y
log_success "System updated"

### ===== DOCKER INSTALL ===== ###
if ! command -v docker >/dev/null 2>&1; then
  log_info "Installing Docker..."
  curl -fsSL https://get.docker.com | sudo sh
  log_success "Docker installed"
else
  log_warn "Docker already installed"
fi

### ===== DOCKER SERVICE ===== ###
sudo systemctl enable --now docker
log_info "Docker service status:"
sudo systemctl status docker --no-pager

### ===== USER PERMISSIONS ===== ###
if ! groups $USER | grep -q docker; then
  sudo usermod -aG docker $USER
  log_warn "User added to docker group (logout/login required)"
fi

### ===== N8N DIRECTORY PERMISSIONS ===== ###
log_info "Fixing n8n data directory permissions..."
sudo mkdir -p /home/atikkiwal/.n8n
sudo chown -R 1000:1000 /home/atikkiwal/.n8n
sudo chmod -R 755 /home/atikkiwal/.n8n
log_success "Permissions fixed for /home/atikkiwal/.n8n"

### ===== REMOVE OLD CONTAINER IF EXISTS ===== ###
if sudo docker ps -a --format '{{.Names}}' | grep -q '^n8n$'; then
  log_warn "Existing n8n container found. Removing..."
  sudo docker rm -f n8n
fi

### ===== RUN N8N CONTAINER (UPDATED) ===== ###
log_info "Starting n8n container..."
sudo docker run -d \
  --name n8n \
  -p 5678:5678 \
  -e N8N_HOST=157.250.197.229 \
  -e N8N_PORT=5678 \
  -e N8N_PROTOCOL=http \
  -e N8N_EDITOR_BASE_URL=http://157.250.197.229:5678 \
  -e N8N_SECURE_COOKIE=false \
  -v /home/atikkiwal/.n8n:/home/node/.n8n \
  --restart unless-stopped \
  n8nio/n8n

### ===== VERIFY ===== ###
log_info "Checking running containers..."
sudo docker ps

log_info "Checking port 5678..."
ss -tulpn | grep 5678 || log_warn "Port 5678 not yet listening (wait a few seconds)"

log_success "n8n deployment completed 🚀"
log_success "Access n8n at: http://157.250.197.229:5678"
