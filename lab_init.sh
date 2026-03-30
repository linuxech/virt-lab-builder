#!/bin/bash

# --- Helper Function: Terminal Spinner ---
spinner() {
    local pid=$1
    local delay=0.1
    local spinstr='|/-\'
    while [ "$(ps a | awk '{print $1}' | grep $pid)" ]; do
        local temp=${spinstr#?}
        printf " [%c]  " "$spinstr"
        local spinstr=$temp${spinstr%"$temp"}
        sleep $delay
        printf "\b\b\b\b\b\b"
    done
    printf "    \b\b\b\b"
}

echo "==========================================="
echo "   Automated Headless Lab Provisioner      "
echo "==========================================="

# 1. Hardware Detection & Safeguards
echo ""
echo "[*] Detecting System Configuration..."
TOTAL_RAM_MB=$(free -m | awk '/^Mem:/{print $2}')
echo "    -> Available Host RAM: ${TOTAL_RAM_MB} MB"

read -p "Enter a name for this Lab (e.g., test-cluster): " LAB_NAME
read -p "How many VMs do you want to spin up?: " VM_COUNT
read -p "Allocate CPU Cores per VM: " ALLOC_CPU
read -p "Allocate RAM per VM in MB (e.g., 1024): " ALLOC_RAM
read -p "Allocate Storage per VM in GB (e.g., 10): " ALLOC_STORAGE

# Hardware Safeguard: Prevent OOM (Out of Memory) crashes on your 8GB host
TOTAL_REQ_RAM=$((ALLOC_RAM * VM_COUNT))
if [ "$TOTAL_REQ_RAM" -ge "$((TOTAL_RAM_MB - 1024))" ]; then
    echo ""
    echo "    [!] CRITICAL WARNING: You are requesting ${TOTAL_REQ_RAM}MB of RAM."
    echo "        Your host only has ${TOTAL_RAM_MB}MB. This will likely crash the host."
    read -p "        Are you absolutely sure you want to proceed? (y/N): " OOM_CONFIRM
    if [[ ! "$OOM_CONFIRM" =~ ^[Yy]$ ]]; then
        echo "    -> Aborting to save the host system. Try fewer VMs or less RAM."
        exit 1
    fi
fi

# 2. OS Selection
echo ""
echo "[*] Operating System Selection"
echo "    1) Debian 12 (Minimal Cloud)"
echo "    2) Ubuntu 24.04 (Minimal Cloud)"
echo "    3) Rocky Linux 9 (RHEL Clone - Ideal for Red Hat practice)"
read -p "Select base OS [1-3]: " OS_CHOICE

case $OS_CHOICE in
    2)
        IMAGE_URL="https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
        IMG_NAME="ubuntu-24.04-generic.qcow2"
        OS_VARIANT="ubuntu22.04" # virt-install fallback
        ;;
    3)
        IMAGE_URL="https://dl.rockylinux.org/pub/rocky/9/images/x86_64/Rocky-9-GenericCloud.latest.x86_64.qcow2"
        IMG_NAME="rocky-9-generic.qcow2"
        OS_VARIANT="rhel9.0"
        ;;
    *)
        IMAGE_URL="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
        IMG_NAME="debian-12-generic.qcow2"
        OS_VARIANT="debian11"
        ;;
esac

# 3. Security & Networking
echo ""
echo "[*] Security Configuration"
if [ ! -f "$HOME/.ssh/id_rsa" ]; then
    ssh-keygen -t rsa -b 4096 -f "$HOME/.ssh/id_rsa" -N "" -q
fi
PUB_KEY=$(cat "$HOME/.ssh/id_rsa.pub")

echo ""
echo "[*] Network Architecture Configuration"
echo "    1) NAT (Isolated Internal Network - Default)"
echo "    2) Bridged (Direct to local router - Warning: High resource usage)"
read -p "Select network type [1/2]: " NET_CHOICE
if [ "$NET_CHOICE" == "2" ]; then
    NETWORK_ARGS="--network bridge=br0" 
else
    NETWORK_ARGS="--network default"
fi

# 4. Environment & Image Sourcing
LAB_DIR="$HOME/labs/$LAB_NAME"
BASE_IMAGE_DIR="$HOME/labs/base_images"
BASE_IMAGE="$BASE_IMAGE_DIR/$IMG_NAME"
INVENTORY_FILE="$LAB_DIR/inventory.ini"

mkdir -p "$LAB_DIR/disks"
mkdir -p "$LAB_DIR/cloud-init"
mkdir -p "$BASE_IMAGE_DIR"
echo "[lab_nodes]" > "$INVENTORY_FILE"

echo ""
echo "[*] Sourcing $IMG_NAME..."
if [ ! -f "$BASE_IMAGE" ]; then
    wget -q --show-progress -O "$BASE_IMAGE" "$IMAGE_URL"
fi

# 5. Provisioning & Execution Loop
echo ""
echo "[*] Igniting Virtual Machines..."

for i in $(seq 1 $VM_COUNT); do
    VM_ID="${LAB_NAME}-node-${i}"
    DISK_PATH="$LAB_DIR/disks/${VM_ID}.qcow2"
    SEED_ISO="$LAB_DIR/cloud-init/${VM_ID}-seed.iso"
    
    # Clone and Resize Disk
    cp "$BASE_IMAGE" "$DISK_PATH"
    qemu-img resize "$DISK_PATH" "${ALLOC_STORAGE}G" > /dev/null 2>&1

    # Generate Cloud-Init
    cat <<EOF > "$LAB_DIR/cloud-init/user-data-${VM_ID}"
#cloud-config
hostname: $VM_ID
manage_etc_hosts: true
users:
  - name: root
    ssh_authorized_keys:
      - $PUB_KEY
  - name: labadmin
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: users, admin
    ssh_authorized_keys:
      - $PUB_KEY
EOF
    touch "$LAB_DIR/cloud-init/meta-data-${VM_ID}"
    cloud-localds "$SEED_ISO" "$LAB_DIR/cloud-init/user-data-${VM_ID}" "$LAB_DIR/cloud-init/meta-data-${VM_ID}"

    # Execute virt-install (Runs in background)
    echo -n "    -> Booting $VM_ID "
    virt-install \
        --name "$VM_ID" \
        --memory "$ALLOC_RAM" \
        --vcpus "$ALLOC_CPU" \
        --disk path="$DISK_PATH",format=qcow2 \
        --disk path="$SEED_ISO",device=cdrom \
        --import \
        --os-variant "$OS_VARIANT" \
        $NETWORK_ARGS \
        --noautoconsole > /dev/null 2>&1 & 
    
    spinner $!
    echo "[Done]"
done

# 6. IP Discovery & Automated Snapshots
echo ""
echo "[*] Waiting for network leases and generating inventory..."
sleep 15 # Give VMs a moment to request DHCP

for i in $(seq 1 $VM_COUNT); do
    VM_ID="${LAB_NAME}-node-${i}"
    
    # Standard libvirt IP discovery protocol
    VM_MAC=$(virsh domiflist "$VM_ID" | grep -o -E "([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}")
    
    echo -n "    -> Locating IP for $VM_ID "
    # Loop until IP is found
    while true; do
        VM_IP=$(virsh net-dhcp-leases default | grep "$VM_MAC" | awk '{print $5}' | cut -d'/' -f1)
        if [ ! -z "$VM_IP" ]; then
            break
        fi
        sleep 5
    done
    echo "[$VM_IP]"
    
    # Write to Ansible inventory
    echo "$VM_ID ansible_host=$VM_IP ansible_user=labadmin" >> "$INVENTORY_FILE"

    # Take the baseline snapshot
    virsh snapshot-create-as "$VM_ID" clean-baseline "Fresh install post-boot" > /dev/null 2>&1
done

echo ""
echo "==========================================="
echo " [SUCCESS] Lab environment is live!"
echo " Inventory file generated at: $INVENTORY_FILE"
echo " To connect to node 1: ssh labadmin@$(grep node-1 "$INVENTORY_FILE" | awk '{print $2}' | cut -d'=' -f2)"
echo "==========================================="
