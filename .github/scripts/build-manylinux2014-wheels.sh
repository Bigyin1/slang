#!/usr/bin/env bash
# SPDX-FileCopyrightText: Michael Popoloski
# SPDX-License-Identifier: MIT

set -euo pipefail

source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
wheelhouse=${1:?Pass an absolute path for the wheelhouse}
work_dir=$(mktemp -d)
python310=/opt/python/cp310-cp310/bin/python

test "$(getconf GNU_LIBC_VERSION)" = 'glibc 2.17'
git config --global --add safe.directory "$source_dir"

# Slang requires GCC 11. The manylinux2014 image provides GCC 10.
mkdir "$work_dir/repos"
cat > "$work_dir/repos/centos-scl-vault.repo" <<'EOF'
[centos-scl-vault]
name=CentOS 7 Software Collections archive
baseurl=https://dl.rockylinux.org/vault/centos/7/sclo/x86_64/rh/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-SIG-SCLo
EOF
yum -y --setopt="reposdir=$work_dir/repos" install devtoolset-11-gcc-c++
export PATH="/opt/rh/devtoolset-11/root/usr/bin:$PATH"
export PIP_DISABLE_PIP_VERSION_CHECK=1

"$python310" -m venv "$work_dir/build-env"
export PATH="$work_dir/build-env/bin:$PATH"
python -m pip install cmake==4.3.2 ninja

python -m pip wheel --no-deps --wheel-dir "$work_dir/pyslang" \
    -Ccmake.define.SLANG_DEP_URL_PREFIX=https://github.com/ "$source_dir"
auditwheel repair --plat manylinux2014_x86_64 -w "$wheelhouse" "$work_dir/pyslang/"*.whl

# Resolve and install the package by name in a fresh CentOS 7 environment.
"$python310" -m venv "$work_dir/test-env"
test_python="$work_dir/test-env/bin/python"
"$test_python" -m pip install --no-index --find-links "$wheelhouse" pyslang-py310
"$test_python" -m pip install pytest
"$test_python" -m pytest -p no:cacheprovider "$source_dir/pyslang/tests"
