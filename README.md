# Домашнее задание к занятию «Prometheus. Часть 2» — Subbotin Stanislav Dmitrievich

## Задание 1
Создано [правило InstanceDown](config/netology-test.yml) с выражением `up == 0` и задержкой 1 минута. Файл подключён в [конфигурации Prometheus](config/prometheus.yaml). Для проверки остановлена служба `node-exporter.service`.

![Pending](screenshots/01-pending.png)

## Задание 2
Установлен Alertmanager 0.35.1, создана [служба systemd](config/alertmanager.service) и [конфигурация](config/alertmanager.yml). Prometheus передаёт оповещения в Alertmanager по адресу `127.0.0.1:9093`. Проверены состояние Firing и активное оповещение в Alertmanager. После проверки Node Exporter запущен обратно. Внешние каналы доставки не настроены, так как задание требует подтверждения в интерфейсе Alertmanager.

![Firing](screenshots/02-firing.png)

![Alertmanager](screenshots/03-alertmanager.png)

## Задание 3
В Docker Engine активирован встроенный экспортёр метрик (`metrics-addr`: `127.0.0.1:9323`), добавлена цель `docker` в конфигурацию Prometheus. Метрики доступны через SSH-туннель.

![Docker metrics](screenshots/04-docker-metrics.png)

![Targets](screenshots/05-targets.png)

## Задание 4*
Создан собственный [дашборд Grafana](config/dashboard.json) с метриками Docker Engine и сервера (CPU, RAM и файловой системы). Проверено получение данных через источник Prometheus.

![Grafana dashboard](screenshots/06-dashboard.png)
