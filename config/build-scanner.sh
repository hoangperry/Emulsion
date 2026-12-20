#!/bin/bash
# Build offline from the unmodified SANE and libusb release archives.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

if [[ $# != 2 || $1 != /* || $2 != /* || ! -d $1 ]]; then
    echo "Usage: $0 /absolute/archive/directory /absolute/output/directory" >&2
    exit 64
fi
archives=$1
output=$2
tmp=$(cd "${TMPDIR:-/tmp}" && pwd -P)
stage=$(mktemp -d "$tmp/emulsion-scanner.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
cd "$stage"
cp "$archives/sane-backends-1.4.0.tar.gz" "$archives/libusb-1.0.30.tar.bz2" .
shasum -a 256 -c - <<'HASHES'
f99205c903dfe2fb8990f0c531232c9a00ec9c2c66ac7cb0ce50b4af9f407a72  sane-backends-1.4.0.tar.gz
fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf  libusb-1.0.30.tar.bz2
HASHES

sdk=$(xcrun --sdk macosx --show-sdk-path)
flags="-O2 -Werror=unguarded-availability-new"

# Keep SDK probes independent of local packages. libusb's pipe2 probe succeeds
# with the macOS 27 SDK but the function is unavailable on macOS 14.
target_env() {
    env -i PATH="$PATH" HOME="$stage" TMPDIR="$stage" SDKROOT="$sdk" \
        MACOSX_DEPLOYMENT_TARGET=14.0 CONFIG_SITE=/dev/null \
        CC="/usr/bin/clang -arch $arch" CXX="/usr/bin/clang++ -arch $arch" \
        CFLAGS="$flags" CXXFLAGS="$flags" lt_cv_sys_max_cmd_len=131072 \
        ac_cv_func_pipe2=no "$@"
}

# The last entry is MODE_INFRARED. Never return a visible-light frame on
# failure to switch lamps, even when the requested scan depth was valid.
enable_infrared() {
    patch -F0 -p0 <<'PATCH'
--- backend/epson2.c
+++ backend/epson2.c
@@ -1 +1,2 @@
+/* Emulsion, 2026-12-20: default IR to 8 bits and propagate lamp errors. */
 /*
@@ -90 +90 @@
-	{0, 0x00, 0x30, 1}
+	{0, 0x00, 0x30, 8}
@@ -2116,2 +2116,5 @@
-	if (s->val[OPT_MODE].w == MODE_INFRARED)
-		esci_enable_infrared(handle);
+	if (s->val[OPT_MODE].w == MODE_INFRARED) {
+		status = esci_enable_infrared(handle);
+		if (status != SANE_STATUS_GOOD)
+			return status;
+	}
PATCH
}

build_slice() (
    arch=$1
    local options=(--host="$2-apple-darwin23" --disable-shared --enable-static
        --disable-dependency-tracking --prefix=/usr)
    mkdir "$arch"
    cd "$arch"
    tar -xjf ../libusb-1.0.30.tar.bz2
    tar -xzf ../sane-backends-1.4.0.tar.gz
    cd libusb-1.0.30
    target_env ./configure --build="$(./config.guess)" "${options[@]}"
    target_env make -j4 -C libusb

    cd ../sane-backends-1.4.0
    enable_infrared
    # Use scanimage's single-channel output for the backend's raw IR plane.
    target_env BACKENDS=epson2 PRELOADABLE_BACKENDS=epson2 \
        CPPFLAGS=-DSANE_FRAME_IR=SANE_FRAME_GRAY \
        USB_CFLAGS=-I../../libusb-1.0.30/libusb USB_LIBS=-lusb-1.0 \
        ac_cv_lib_jpeg_jpeg_start_decompress=no ac_cv_lib_tiff_TIFFFdOpen=no \
        ac_cv_lib_png_png_init_io=no \
        ./configure --build="$(./config.guess)" "${options[@]}" --sysconfdir=/etc \
        --enable-preload --disable-dynamic --with-usb=yes --disable-nls \
        --without-usb-record-replay --without-poppler-glib --without-systemd \
        --without-gphoto2 --without-snmp --without-avahi --without-libcurl
    target_env make -j4 -C lib
    target_env make -j4 -C sanei
    target_env make -C backend dll-preload.h
    # Only the upstream preload table stores differently typed function pointers.
    target_env make -C backend libdll_preload_la-dll.lo \
        CFLAGS="$flags -Wno-error=incompatible-function-pointer-types"
    target_env make -j4 -C backend libsane_la-dll-s.lo sane_strstatus.lo libepson2.la
    # Link objects directly. SANE's bundled libtool nests the static USB archive
    # in libsane.a on Darwin, preventing the linker from resolving its symbols.
    target_env make -j4 -C frontend scanimage scanimage_DEPENDENCIES= \
        scanimage_LDADD="../backend/libsane_la-dll-s.o ../backend/libdll_preload_la-dll.o \
        ../backend/sane_strstatus.o ../backend/.libs/libepson2.a ../sanei/.libs/libsanei.a \
        ../lib/.libs/liblib.a ../../libusb-1.0.30/libusb/.libs/libusb-1.0.a -lobjc -framework Security"
    lipo frontend/scanimage -verify_arch "$arch"
    otool -L frontend/scanimage | awk 'NR > 1 && $1 !~ /^\/(usr\/lib|System\/Library)\// {print; exit 1}'
    mv frontend/scanimage "$stage/scanimage-$arch"
)

build_slice arm64 aarch64
build_slice x86_64 x86_64
mkdir -p "$output"
mkdir -p "$output/Licenses"
cp arm64/sane-backends-1.4.0/COPYING "$output/Licenses/SANE-GPL-2.0.txt"
cp arm64/libusb-1.0.30/COPYING "$output/Licenses/libusb-LGPL-2.1.txt"
cat > "$output/Licenses/Scanner.txt" <<'NOTICE'
Emulsion runs scanimage as a separate program. It comes without warranty.
This build includes SANE Backends 1.4.0 (GNU GPL v2), scanimage by Andreas
Beck, David Mosberger, Rolf Bensch and the SANE Project, the epson2 backend
by Tower Technologies and contributors, and libusb 1.0.30 (GNU LGPL v2.1
or later) by the libusb authors. See the accompanying licenses and source
archives for full copyright notices and redistribution terms.

Emulsion changes, 2026-12-20. Preload only epson2, use grayscale storage for
the infrared frame, default IR to 8 bits and stop if the lamp command fails.
Emulsion explicitly requests 16 bits. The linked libusb source is unmodified.

The matching scanner-source.zip on the same GitHub release includes both
source archives and the patch and build script. To rebuild or relink on
macOS with Xcode, run this in the extracted folder

  bash build-scanner.sh "$PWD" "$PWD/slices"

https://github.com/hoangperry/Emulsion/releases
https://gitlab.com/sane-project/backends
https://github.com/libusb/libusb
NOTICE
mv scanimage-arm64 scanimage-x86_64 "$output/"
