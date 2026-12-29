#!/usr/bin/bash
# VM disk only. The password is public on purpose (see README).
set -euo pipefail
id test >/dev/null 2>&1 && exit 0
useradd --create-home --groups wheel test
echo 'test:test' | chpasswd
