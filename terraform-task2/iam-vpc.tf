resource "yandex_resourcemanager_folder_iam_member" "vpc" {
  folder_id = var.folder_id
  role      = "vpc.publicAdmin"
  member    = "serviceAccount:${yandex_iam_service_account.ig.id}"
}
