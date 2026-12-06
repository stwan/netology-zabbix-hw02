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
