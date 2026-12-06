# Домашнее задание к занятию «Система мониторинга Prometheus» — Subbotin Stanislav Dmitrievich

## Задание 1

Установлен Prometheus 3.13.6 из бинарного архива, создан системный пользователь `prometheus`. Создана служба `prometheus.service`, проверены запуск, остановка и перезапуск через `systemctl`.

![Статус Prometheus](screenshots/01-prometheus-status.png)

## Задание 2

Установлен Node Exporter 1.13.1 из бинарного архива. Создана служба `node-exporter.service`, проверены запуск, остановка и перезапуск через `systemctl`.

![Статус Node Exporter](screenshots/02-node-exporter-status.png)

## Задание 3

В конфигурации `/etc/prometheus/prometheus.yaml` добавлены две цели сбора метрик: `127.0.0.1:9090` (Prometheus) и `127.0.0.1:9100` (Node Exporter). После перезапуска обе цели находятся в состоянии UP.

![Configuration](screenshots/03-prometheus-configuration.png)

![Targets](screenshots/04-prometheus-targets.png)

## Задание 4*

Установлена Grafana OSS 13.3.2 из официального DEB-пакета. В профиле пользователя указано ФИО. В используемой версии расположение меню профиля отличается от версии из лекции.

![Профиль Grafana](screenshots/05-grafana-profile.png)

## Задание 5*

В Grafana подключён источник данных Prometheus по адресу `http://127.0.0.1:9090`. Проверена доступность источника, импортирован дашборд [Node Exporter Full (ID 1860)](https://grafana.com/grafana/dashboards/1860-node-exporter-full/) для просмотра метрик сервера.

![Источник данных](screenshots/06-grafana-datasource.png)

![Дашборд](screenshots/07-grafana-dashboard.png)
