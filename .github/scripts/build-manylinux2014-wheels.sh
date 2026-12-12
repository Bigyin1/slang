#!/usr/bin/env bash
# SPDX-FileCopyrightText: Michael Popoloski
# SPDX-License-Identifier: MIT

set -euo pipefail

source_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
wheelhouse=${1:?Pass an absolute path for the wheelhouse}
work_dir=$(mktemp -d)
python310=/opt/python/cp310-cp310/bin/python
nanobind_version=3.0.1
nanobind_revision=db4827f06f6f1680e5d4004c95fc8d69299dba8b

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
python -m pip install cmake==4.3.2 ninja scikit-build-core typing-extensions "nanobind==$nanobind_version"

# The published backend wheels require a newer glibc. Build the matching
# CPython 3.10 backend from the same nanobind release as the extension.
git clone --branch "v$nanobind_version" --depth 1 --recurse-submodules --shallow-submodules \
    https://github.com/wjakob/nanobind.git "$work_dir/nanobind"
test "$(git -C "$work_dir/nanobind" rev-parse HEAD)" = "$nanobind_revision"
python -m pip wheel --no-build-isolation --no-deps --wheel-dir "$work_dir/backend" \
    "$work_dir/nanobind/nanobind-backend"
auditwheel repair --plat manylinux2014_x86_64 -w "$wheelhouse" "$work_dir/backend/"*.whl
python -m pip install --no-index "$wheelhouse"/nanobind_backend-*.whl

python -m pip wheel --no-build-isolation --no-deps --wheel-dir "$work_dir/pyslang" \
    -Ccmake.define.SLANG_DEP_URL_PREFIX=https://github.com/ "$source_dir"
auditwheel repair --plat manylinux2014_x86_64 -w "$wheelhouse" "$work_dir/pyslang/"*.whl

# Test both repaired wheels in a fresh Python 3.10 environment on glibc 2.17.
"$python310" -m venv "$work_dir/test-env"
test_python="$work_dir/test-env/bin/python"
"$test_python" -m pip install --no-index "$wheelhouse"/*.whl
"$test_python" -m pip install pytest
"$test_python" -m pytest -p no:cacheprovider "$source_dir/pyslang/tests"
