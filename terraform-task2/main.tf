terraform {
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "= 0.261.0"
    }
  }
}

variable "cloud_id" {
  type = string
}

variable "folder_id" {
  type = string
}

variable "zone" {
  type    = string
  default = "ru-central1-e"
}

provider "yandex" {
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = var.zone
}

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2204-lts"
}

resource "yandex_vpc_network" "hw" {
  name = "netology-ha2-network"
}

resource "yandex_vpc_subnet" "hw" {
  name           = "netology-ha2-subnet"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw.id
  v4_cidr_blocks = ["10.70.2.0/24"]
}

resource "yandex_vpc_security_group" "web" {
  name       = "netology-ha2-web-sg"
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

resource "yandex_iam_service_account" "ig" {
  folder_id   = var.folder_id
  name        = "netology-ha2-sa"
  description = "Netology cloud high availability task 2"
}

resource "yandex_resourcemanager_folder_iam_member" "compute" {
  folder_id = var.folder_id
  role      = "compute.editor"
  member    = "serviceAccount:${yandex_iam_service_account.ig.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "lb" {
  folder_id = var.folder_id
  role      = "load-balancer.editor"
  member    = "serviceAccount:${yandex_iam_service_account.ig.id}"
}

resource "yandex_compute_instance_group" "web" {
  name                = "netology-ha2-ig"
  folder_id           = var.folder_id
  service_account_id  = yandex_iam_service_account.ig.id
  deletion_protection = false

  instance_template {
    name        = "netology-ha2-web-{instance.index}"
    platform_id = "standard-v3"

    resources {
      cores         = 2
      memory        = 2
      core_fraction = 20
    }

    boot_disk {
      mode = "READ_WRITE"

      initialize_params {
        image_id = data.yandex_compute_image.ubuntu.id
        type     = "network-hdd"
        size     = 10
      }
    }

    network_interface {
      network_id         = yandex_vpc_network.hw.id
      subnet_ids         = [yandex_vpc_subnet.hw.id]
      security_group_ids = [yandex_vpc_security_group.web.id]
      nat                = true
    }

    metadata = {
      user-data = file("${path.module}/cloud-init.yaml")
    }
  }

  scale_policy {
    fixed_scale {
      size = 2
    }
  }

  allocation_policy {
    zones = [var.zone]
  }

  deploy_policy {
    max_expansion   = 0
    max_unavailable = 1
    max_creating    = 2
    max_deleting    = 1
  }

  load_balancer {
    target_group_name = "netology-ha2-targets"
  }

  depends_on = [
    yandex_resourcemanager_folder_iam_member.compute,
    yandex_resourcemanager_folder_iam_member.lb,
    yandex_resourcemanager_folder_iam_member.vpc
  ]
}

resource "yandex_lb_network_load_balancer" "web" {
  name = "netology-ha2-lb"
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
    target_group_id = yandex_compute_instance_group.web.load_balancer[0].target_group_id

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

output "instance_group_id" {
  value = yandex_compute_instance_group.web.id
}

output "service_account_id" {
  value = yandex_iam_service_account.ig.id
}

output "load_balancer_id" {
  value = yandex_lb_network_load_balancer.web.id
}

output "target_group_id" {
  value = yandex_compute_instance_group.web.load_balancer[0].target_group_id
}

output "load_balancer_ip" {
  value = one(one(yandex_lb_network_load_balancer.web.listener).external_address_spec).address
}
