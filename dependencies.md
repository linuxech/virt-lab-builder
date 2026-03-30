Core Technologies & Dependencies
This project relies on a stack of native Linux virtualization tools. By combining the bare-metal performance of KVM with the automated bootstrapping capabilities of cloud-init, the scripts achieve a cloud-like provisioning experience directly on local hardware.

Below is a breakdown of the key packages used, what they do, and exactly how the scripts utilize them.

1. KVM & QEMU (qemu-kvm)
What it is: KVM (Kernel-based Virtual Machine) is a virtualization module built directly into the Linux kernel that turns the host machine into a hypervisor. QEMU is a machine emulator that provides the virtual hardware (CPU, memory, disks, network interfaces) to the guest OS.

How it is used: This is the foundational engine of the entire lab. KVM ensures your virtual machines run at near bare-metal speeds, which is strictly necessary to run multiple VMs efficiently on an 8GB RAM host.

2. Libvirt (libvirt-daemon-system, libvirt-clients)
What it is: Libvirt is an open-source API, daemon, and management tool for managing platform virtualization. It acts as the universal translator between user commands and the underlying KVM/QEMU hypervisor.

How it is used: * The scripts use the virsh command-line utility (part of libvirt-clients) to manage the lifecycle of the VMs.

virsh net-dhcp-leases queries the built-in DHCP server to automatically discover the IP addresses of newly booted VMs.

virsh snapshot-create-as creates the instant rollback states.

virsh destroy and virsh undefine are used in the teardown script to aggressively kill processes and remove the VMs from memory.

3. Virt-Install (virt-install)
What it is: A command-line tool for provisioning new virtual machines using the libvirt management library.

How it is used: It is the execution engine inside the lab_init.sh loop. Instead of triggering a graphical OS installer, we pass the --import flag to virt-install. This tells the hypervisor to skip the installation phase entirely, attach the cloned virtual disk, and boot it directly in the background (--noautoconsole).

4. QEMU Utilities (qemu-utils)
What it is: A collection of tools for creating, converting, and modifying virtual disk images.

How it is used: The scripts download a highly compressed, pre-built "Cloud Image" (usually around 2GB). To give your VMs the storage space you requested (e.g., 20GB), the script uses qemu-img resize to instantly expand the virtual hard drive before booting.

5. Cloud-Init & Local Data Sources (cloud-image-utils)
What it is: cloud-init is the industry standard method for cross-platform cloud instance initialization. It configures the system on its very first boot.

How it is used: To pass network configurations, hostnames, and SSH keys to the VM without manually logging in, the script writes a YAML file (user-data). The cloud-localds command then packages that text file into a .iso file. KVM mounts this ISO as a virtual CD-ROM, which the VM reads on boot to configure itself securely.

6. Wget (wget)
What it is: A standard, non-interactive network downloader.

How it is used: It fetches the official, untouched .qcow2 cloud images directly from the Debian, Ubuntu, or Rocky Linux repositories, ensuring you always start with a clean, verified, and minimal operating system.
