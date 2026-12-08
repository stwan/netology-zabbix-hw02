terraform {
  required_version = ">= 1.3.0"
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.156.0, < 1.0.0"
    }
  }
}

provider "yandex" {
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = var.zone
}

variable "cloud_id" { type = string }
variable "folder_id" { type = string }
variable "zone" { type = string }

variable "image_family" {
  type    = string
  default = "ubuntu-2204-lts"
}

data "yandex_compute_image" "ubuntu" {
  family = var.image_family
}

resource "yandex_vpc_network" "hw" {
  name = "netology-ha-network"
}

resource "yandex_vpc_subnet" "hw" {
  name           = "netology-ha-subnet"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw.id
  v4_cidr_blocks = ["10.70.1.0/24"]
}

resource "yandex_vpc_security_group" "web" {
  name       = "netology-ha-web-sg"
  network_id = yandex_vpc_network.hw.id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "web" {
  count       = 2
  name        = "netology-ha-web-${count.index + 1}"
  zone        = var.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      size     = 10
      type     = "network-hdd"
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.hw.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.web.id]
  }

  metadata = {
    user-data = file("${path.module}/cloud-init.yaml")
  }
}

resource "yandex_lb_target_group" "web" {
  name = "netology-ha-targets"

  dynamic "target" {
    for_each = yandex_compute_instance.web
    content {
      subnet_id = yandex_vpc_subnet.hw.id
      address   = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_lb_network_load_balancer" "web" {
  name = "netology-ha-lb"
  type = "external"

  listener {
    name        = "http"
    port        = 80
    target_port = 80
    protocol    = "tcp"

    external_address_spec {
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.web.id
    healthcheck {
      name                = "http-healthcheck"
      interval            = 5
      timeout             = 2
      healthy_threshold   = 2
      unhealthy_threshold = 2
      http_options {
        port = 80
        path = "/"
      }
    }
  }
}

output "load_balancer_ip" {
  value = tolist(tolist(yandex_lb_network_load_balancer.web.listener)[0].external_address_spec)[0].address
}
output "load_balancer_id" {
  value = yandex_lb_network_load_balancer.web.id
}
output "target_group_id" {
  value = yandex_lb_target_group.web.id
}
output "vm_private_ips" {
  value = yandex_compute_instance.web[*].network_interface[0].ip_address
}
