# Базовый облачный образ Ubuntu 22.04
resource "libvirt_volume" "ubuntu_base" {
  name   = "ubuntu-base.qcow2"
  pool   = "default"
  source = "https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
  format = "qcow2"
}

# Диск конкретной VM, созданный поверх базового образа (copy-on-write)
resource "libvirt_volume" "k3s_node_disk" {
  name           = "k3s-node.qcow2"
  pool           = "default"
  base_volume_id = libvirt_volume.ubuntu_base.id
  size           = 30 * 1024 * 1024 * 1024  # 30 ГБ
}

resource "libvirt_cloudinit_disk" "k3s_init" {
  name      = "k3s-cloudinit.iso"
  pool      = "default"
  user_data = templatefile("${path.module}/cloud-init.yaml.tpl", {})
}

resource "libvirt_domain" "k3s_node" {
  name   = "k3s-node"
  memory = 6144  # 6 ГБ
  vcpu   = 3

  cloudinit = libvirt_cloudinit_disk.k3s_init.id

  disk {
    volume_id = libvirt_volume.k3s_node_disk.id
  }

  network_interface {
    network_name   = "default"
    wait_for_lease = true
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "spice"
    listen_type = "address"
    autoport    = true
  }
}

output "k3s_node_ip" {
  value = libvirt_domain.k3s_node.network_interface[0].addresses[0]
}
