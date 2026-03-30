#!/bin/bash

echo "==========================================="
echo "   Automated Headless Lab Teardown         "
echo "==========================================="
echo ""

read -p "Enter the exact name of the Lab to destroy: " LAB_NAME

LAB_DIR="$HOME/labs/$LAB_NAME"

if [ ! -d "$LAB_DIR" ]; then
    echo "    [!] Error: Lab directory $LAB_DIR does not exist."
    exit 1
fi

echo ""
echo "    [!] WARNING: This will permanently delete all VMs, disks, and configurations for '$LAB_NAME'."
read -p "    Are you absolutely sure you want to proceed? (y/N): " CONFIRM

if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "    -> Teardown aborted. Your lab is safe."
    exit 0
fi

echo ""
echo "[*] Commencing Teardown Sequence..."

# Find all VMs associated with this lab name
VM_LIST=$(virsh list --all --name | grep "^${LAB_NAME}-node-")

if [ -z "$VM_LIST" ]; then
    echo "    -> No VMs found registered in KVM for $LAB_NAME."
else
    for VM_ID in $VM_LIST; do
        echo "    -> Destroying $VM_ID..."
        
        # Force power off
        virsh destroy "$VM_ID" > /dev/null 2>&1
        
        # Remove from KVM, including any snapshots we created
        virsh undefine "$VM_ID" --remove-all-storage --snapshots-metadata > /dev/null 2>&1
        
        echo "       [Done]"
    done
fi

echo ""
echo "[*] Cleaning up filesystem..."
rm -rf "$LAB_DIR"
echo "    -> Removed $LAB_DIR"

echo ""
echo "[+] Teardown complete. All hardware resources reclaimed."
