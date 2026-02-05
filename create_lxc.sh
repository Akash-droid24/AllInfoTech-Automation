#!/bin/bash

# -------- VARIABLES --------
CTID=101
HOSTNAME=docker-lxc
TEMPLATE=ubuntu-22.04-standard_22.04-1_amd64.tar.zst
STORAGE=local
ROOTFS=local-lvm:10
MEMORY=2048
CORES=2
BRIDGE=vmbr0

# -------- DOWNLOAD TEMPLATE --------
echo "Downloading LXC template..."
pveam download $STORAGE $TEMPLATE

# -------- CREATE CONTAINER --------
echo "Creating LXC container..."
pct create $CTID $STORAGE:vztmpl/$TEMPLATE \
  --hostname $HOSTNAME \
  --memory $MEMORY \
  --cores $CORES \
  --rootfs $ROOTFS \
  --net0 name=eth0,bridge=$BRIDGE,ip=dhcp \
  --ostype ubuntu \
  --features nesting=1,keyctl=1

# -------- DOCKER SUPPORT CONFIG --------
echo "Configuring Docker support..."
cat <<EOF >> /etc/pve/lxc/$CTID.conf
lxc.apparmor.profile: unconfined
lxc.cgroup2.devices.allow: a
lxc.cap.drop:
EOF

# -------- START CONTAINER --------
echo "Starting container..."
pct start $CTID

# -------- ENTER CONTAINER --------
echo "Entering container..."
pct enter $CTID
