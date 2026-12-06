# Домашнее задание к занятию «Система мониторинга Zabbix. Часть 2» — Subbotin Stanislav Dmitrievich

Стенд: Zabbix Server 8.0.0, две виртуальные машины Debian 12 и Debian 11 в Yandex Cloud. Использованы ранее установленные агенты. В версии 8.0 раздел Configuration называется Data collection.

## Задание 1

Создан шаблон **Задание 1** (`Zadanie_1`), содержащий элементы данных для измерения загрузки CPU и RAM в процентах. Ключи `hw03.cpu.idle` и `hw03.ram.used` являются псевдонимами стандартных ключей агента `system.cpu.util[all,idle,avg1]` и `vm.memory.size[pused]`. Для CPU используется предобработка JavaScript `return 100 - Number(value);`. Интервал — 30 секунд. Пользовательские ключи позволяют избежать конфликта с ранее подключённым шаблоном Linux by Zabbix agent.

![Шаблон «Задание 1»](screenshots/01-template.png)

## Задание 2

Настроены два агента в пассивном режиме. Разрешённый сервер — `10.128.0.31` (на первом агенте также localhost).

| Хост | IP | ОС |
|---|---|---|
| subbotinsd-1 | 10.128.0.31 | Debian 12 |
| subbotinsd-2 | 10.128.0.28 | Debian 11 |

Результат показан совместно с заданием 3.

## Задание 3

Шаблон «Задание 1» привязан к обоим хостам. На момент проверки оба агента доступны (зелёный ZBX); получение метрик подтверждено через Latest data и API.

![Хосты с привязанным шаблоном](screenshots/02-hosts.png)

## Задание 4

Создан дашборд «Задание 4» с четырьмя графиками загрузки CPU и RAM для двух хостов.

![Дашборд](screenshots/03-dashboard.png)

## Задание 5 со звёздочкой

Создана карта «Задание 5», на которой размещены два хоста. Линк связан с триггером `nodata(/subbotinsd-2/agent.ping,2m)=1`. При выключении ВМ netology-monitoring триггер сработал, линк стал красным пунктирным. После испытания ВМ была запущена обратно.

![Срабатывание триггера](screenshots/04-map-trigger.png)

## Задание 6 со звёздочкой

Создан гибкий UserParameter `hw03.bash[*]`, вызывающий Bash-скрипт с аргументом. Аргумент 1 возвращает ФИО из файла `fio.txt`, аргумент 2 — дату. Оба элемента добавлены в шаблон.

```bash
#!/bin/bash
set -eu
case "${1:-}" in
  1) cat "$(dirname "$0")/fio.txt" ;;
  2) date '+%Y-%m-%d' ;;
  *) printf 'Unsupported argument\n'; exit 1 ;;
esac
```

![Latest data — Bash](screenshots/05-bash-latest-data.png)

## Задание 7 со звёздочкой

Доработан Python-скрипт из лекции (слайды 40–48). Сохранены режимы `-ping <адрес>` (измеренная задержка в мс), `-simple_print <текст>` (возврат переданного текста), обработка неизвестного аргумента. Добавлены режимы 1 (ФИО) и 2 (дата). Вместо `os.popen` применяется `subprocess.run` без оболочки. Все пять элементов данных добавлены в шаблон «Задание 1». Для проверяемой в стенде метрики ping выбран loopback 127.0.0.1; произвольный доступный адрес передаётся вторым аргументом.

```python
#!/usr/bin/env python3
# Adapted from test_python_script.py, lecture slide 41.
from datetime import date
from pathlib import Path
import os
import re
import subprocess
import sys


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else ''
    value = sys.argv[2] if len(sys.argv) > 2 else ''
    if arg == '1':
        print(Path(__file__).with_name('fio.txt').read_text(encoding='utf-8').strip())
    elif arg == '2':
        print(date.today().isoformat())
    elif arg == '-ping':
        # Keep the lecture's latency measurement, without shell interpretation.
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9.:-]{0,252}', value):
            raise SystemExit('Missing or invalid ping target')
        try:
            result = subprocess.run(
                ['ping', '-c', '1', '-W', '1', '--', value],
                capture_output=True, text=True, timeout=2,
                env=dict(os.environ, LC_ALL='C'), check=True)
        except (OSError, subprocess.SubprocessError) as exc:
            raise SystemExit(f'Ping failed: {exc}')
        match = re.search(r'time[=<]\s*([0-9.]+)\s*ms', result.stdout)
        if not match:
            raise SystemExit('No RTT in ping output')
        print(match.group(1))
    elif arg == '-simple_print':
        print(value)
    else:
        print(f'unknown input: {arg}')


if __name__ == '__main__':
    main()
```

Конфигурация агента (псевдонимы и UserParameter):

```ini
# Separate keys avoid conflicts with the existing Linux template.
Alias=hw03.cpu.idle:system.cpu.util[all,idle,avg1]
Alias=hw03.ram.used:vm.memory.size[pused]
UserParameter=hw03.bash[*],/bin/bash /opt/netology-hw03/bash-metric.sh "$1"
UserParameter=hw03.python[*],/usr/bin/python3 /opt/netology-hw03/python-metric.py "$1" "$2"
```

![Latest data — Python](screenshots/06-python-latest-data.png)

## Задание 8 со звёздочкой

Правило «Задание 8» выполняет проверку `agent.hostname` на порту 10050 с интервалом 1 минута для двух адресов `10.128.0.31,10.128.0.28`. Действие `HW03 Discovery: link Zadanie_1` настроено на добавление обнаруженного доступного агента в группу Linux servers и привязку шаблона. Оба существующих хоста обнаружены, действие настроено; повторное создание или удаление уже зарегистрированных хостов для демонстрации не выполнялось.

![Правило обнаружения](screenshots/07-discovery-rule.png)

![Обнаруженные хосты](screenshots/08-discovered-hosts.png)

## Задание 9 со звёздочкой

На основе примеров лекции (слайды 70–71) подготовлены [Vagrantfile](Vagrantfile) и [zabbix-agent.sh](zabbix-agent.sh). Сохранён принцип создания двух ВМ, подключения к общей сети через bridge и автоматической установки агента через shell-provisioning. Версии адаптированы к Ubuntu 24.04 и Zabbix 8.0, добавлены пользовательские параметры и псевдонимы из нашего шаблона. Предустановленные пароли и изменение sudoers/root-пароля из примера не используются.

Для запуска в отдельной лабораторной сети задайте свободные IP двух ВМ и IP сервера мониторинга (сервер должен иметь маршрут к агентам по TCP 10050). Адреса по умолчанию — пример из лекции, не адреса Yandex Cloud. Перед запуском проверьте, что они свободны, а сетевой интерфейс bridge выбран правильно. Измените IP-диапазон правила «Задание 8» на адреса новых ВМ. Не используйте эти имена одновременно с существующими хостами без отдельной настройки стенда.

Пример настройки (Git Bash, значения из лекции — заменить при необходимости):

```bash
export ZABBIX_SERVER=192.168.0.138
export ZABBIX_AGENT1_IP=192.168.0.20
export ZABBIX_AGENT2_IP=192.168.0.21
vagrant validate
vagrant up --provider=virtualbox
```

Файлы подготовлены для отдельного Vagrant-стенда; фактический запуск Vagrant/VirtualBox не выполнялся, поскольку в задании требуется предоставить файлы. Работоспособность пользовательских параметров проверена на существующих двух облачных ВМ.

Источники примеров: лекция «Система мониторинга Zabbix. Часть 2», слайды 41, 70–71. [Vagrantfile преподавателя](https://github.com/Belfi-Gor/adminguide/blob/main/bootstrap/vagrant/ubuntu%2Bzabbix-agent/Vagrantfile), [zabbix-agent.sh преподавателя](https://github.com/Belfi-Gor/adminguide/blob/main/bootstrap/vagrant/ubuntu%2Bzabbix-agent/zabbix-agent.sh) (ссылки из PDF, прямой доступ к репозиторию при подготовке не подтверждён).
