#!/bin/bash

while getopts "a:c:" opt; do
  case $opt in
    a)
  ARCH=$OPTARG ;;
    c)
  FLAVOR=$OPTARG ;;
    :)
      echo "Option -$OPTARG requires an argument." >&2
      exit 1
      ;;
  esac
done

if [[ -z "${ARCH}" ]] ; then
  echo 'You need to input arch with -a ARCH.'
  echo 'Supported archs are:'
  echo -e '\tarm arm64 mips mips64 x86 x86_64'
  exit 1
fi

source ../../AVP/android-setup-light.sh

LOCAL_PATH=$($READLINK -f .)
mkdir -p ../prebuilt/ffmpeg
PREBUILT_DIR=$($READLINK -f ../prebuilt/ffmpeg)

ANDROID_API=21

ARCH_CONFIG_OPT=

case "${ARCH}" in
  'arm')
    ARCH_TRIPLET='arm-linux-androideabi'
    CLANG_TRIPLET='armv7a-linux-androideabi'
    ABI='armeabi-v7a'
    ARCH_CFLAGS='-march=armv7-a -mfpu=neon -mfloat-abi=softfp -mthumb'
    ARCH_LDFLAGS='-march=armv7-a -Wl,--fix-cortex-a8,-z,max-page-size=16384' ;;
  'arm64')
    ARCH_TRIPLET='aarch64-linux-android'
    CLANG_TRIPLET=${ARCH_TRIPLET}
    ABI='arm64-v8a'
    ARCH_LDFLAGS='-Wl,-z,max-page-size=16384' ;;
  'x86')
    ARCH_TRIPLET='i686-linux-android'
    CLANG_TRIPLET=${ARCH_TRIPLET}
    ARCH_CONFIG_OPT='--disable-asm'
    ARCH_CFLAGS='-march=i686 -mtune=i686 -mssse3 -mfpmath=sse -m32'
    ARCH_LDFLAGS='-Wl,-z,max-page-size=16384'
    ABI='x86' ;;
  'x86_64')
    ARCH_TRIPLET='x86_64-linux-android'
    CLANG_TRIPLET=${ARCH_TRIPLET}
    ABI='x86_64'
    ARCH_CFLAGS='-march=x86-64 -msse4.2 -mpopcnt -m64 -mtune=x86-64'
    ARCH_LDFLAGS='-Wl,-z,max-page-size=16384' ;;
  *)
    echo "Arch ${ARCH} is not supported."
    exit 1 ;;
esac

#here we source a file that sets CONFIG_LIBAV string to the config we want
if [ -f "${FLAVOR}" ]; then
  . "${FLAVOR}"
  FLAVOR=$(echo "${FLAVOR}" | $SED -E 's/config_(.+)\.sh/\1/')
else
  FLAVOR='default'
  CONFIG_LIBAV=
fi

if [ -f "${PREBUILT_DIR}/dist-${FLAVOR}-${ABI}/lib/libavcodec.so" ]; then
  echo "Already built for ${FLAVOR}-${ABI}"
  exit 0
fi

FFMPEG_GIT_URL="${FFMPEG_GIT_URL:-https://github.com/FFmpeg/FFmpeg.git}"

if [ ! -d ffmpeg.git ]; then
  git clone "${FFMPEG_GIT_URL}" ffmpeg.git --bare --depth=1 -b n9.1
fi


FFMPEG_BARE_PATH=$($READLINK -f ffmpeg.git)

FFMPEG_DIR="$(mktemp -d)"
#FFMPEG_DIR="$PWD/ffmpeg-$ABI"
mkdir -p $FFMPEG_DIR
git clone "${FFMPEG_BARE_PATH}" "${FFMPEG_DIR}"

DAV1D_DIR=$($READLINK -f ../dav1d-android-builder)
DAV1D_PREBUILT=$($READLINK -f ../prebuilt/dav1d)
DAV1D_LIB=${DAV1D_PREBUILT}/lib/${ABI}

# FFmpeg's configure compiles against <dav1d/dav1d.h>. prebuilt-dav1d only ships the .so files (and
# vcs_version.h), and dav1d-android-builder skips cloning the dav1d sources when those .so already exist,
# so the headers can be missing: fetch the sources (only the headers are used here) when needed.
if [ ! -f "${DAV1D_DIR}/dav1d/include/dav1d/dav1d.h" ] && [ ! -f "${DAV1D_PREBUILT}/include/dav1d/dav1d.h" ]; then
  DAV1D_TAG=$($SED -nE 's/.*clone .*dav1d -b ([0-9][0-9.]*).*/\1/p' "${DAV1D_DIR}/build.sh" 2>/dev/null | head -n 1)
  DAV1D_TAG=${DAV1D_TAG:-1.5.5}
  echo "dav1d headers not found, cloning dav1d ${DAV1D_TAG} into ${DAV1D_DIR}/dav1d"
  for DAV1D_URL in "${DAV1D_GIT_URL:-https://code.videolan.org/videolan/dav1d}" https://github.com/videolan/dav1d.git; do
    git -c http.sslVerify=false clone --depth 1 -b "${DAV1D_TAG}" "${DAV1D_URL}" "${DAV1D_DIR}/dav1d" && break
    rm -rf "${DAV1D_DIR}/dav1d"
  done
  if [ ! -f "${DAV1D_DIR}/dav1d/include/dav1d/dav1d.h" ]; then
    echo "ERROR: dav1d headers are missing and cloning dav1d ${DAV1D_TAG} failed" >&2
    rm -Rf "${FFMPEG_DIR}"
    exit 1
  fi
fi

OPUS_DIR=$($READLINK -f ../opus-android-builder)
OPUS_PREBUILT=$($READLINK -f ../prebuilt/opus)
OPUS_LIB=${OPUS_PREBUILT}/lib/${ABI}

OPENSSL_PREBUILT=$($READLINK -f ../prebuilt/openssl)
OPENSSL_LIB=${OPENSSL_PREBUILT}/dist-${ABI}/lib

LIBXML2_PREBUILT=$($READLINK -f ../prebuilt/libxml2)
LIBXML2_LIB=${LIBXML2_PREBUILT}/lib/${ABI}

LIBMYSOFA_PREBUILT=$($READLINK -f ../prebuilt/libmysofa)
LIBMYSOFA_LIB=${LIBMYSOFA_PREBUILT}/lib/${ABI}

echo "dav1d dir is at ${DAV1D_DIR}"
echo "libopus dir is at ${OPUS_DIR}"
echo "openssl dir is at ${OPENSSL_PREBUILT}"
echo "libxml2 dir is at ${LIBXML2_PREBUILT}"

pushd "${FFMPEG_DIR}"

git clean -fdx
#git checkout 2e2b44baba575a33aa66796bc0a0f93070ab6c53
#git apply "${LOCAL_PATH}/config_opus.patch"
cat "${LOCAL_PATH}/config_opus.patch" | patch -p 1
cat "${LOCAL_PATH}/atempo.patch" | patch -p 1
cat "${LOCAL_PATH}/sofalizer.patch" | patch -p 1
# Restore pre-9 TLS defaults for all requests, including nested HLS opens.
# Connections remain encrypted but certificates and hostnames are not verified.
git apply "${LOCAL_PATH}/tls_verify_default.patch" || exit 1

OS=$(uname -s | tr '[:upper:]' '[:lower:]')
CROSS_DIR=$NDK_PATH/toolchains/llvm/prebuilt/${OS}-x86_64
CROSS_PREFIX="${CROSS_DIR}/bin/${ARCH_TRIPLET}"

mkdir -p "${PREBUILT_DIR}/dist-${FLAVOR}-${ABI}"

# libxml2 (static) is found through its pkg-config file; the DASH demuxer needs it.
# The libxml-2.0.pc shipped in prebuilt-libxml2 was generated on another machine: it carries that machine's
# absolute prefix and "Requires: zlib" (no zlib.pc is on this isolated search path), so use a copy with the
# prefix fixed and zlib passed as -lz (zlib is part of the NDK sysroot).
LIBXML2_PC_DIR="${FFMPEG_DIR}/avp-pkgconfig"
mkdir -p "${LIBXML2_PC_DIR}"
if ! $SED -E -e "s#^prefix=.*#prefix=${LIBXML2_PREBUILT}#" \
             -e "s#^libdir=.*#libdir=${LIBXML2_LIB}#" \
             -e '/^Requires:/d' \
             -e 's#^(Libs:.*)$#\1 -lz#' \
             "${LIBXML2_LIB}/pkgconfig/libxml-2.0.pc" > "${LIBXML2_PC_DIR}/libxml-2.0.pc"; then
  echo "ERROR: cannot read ${LIBXML2_LIB}/pkgconfig/libxml-2.0.pc (is libxml2 built for ${ABI}?)" >&2
  popd
  rm -Rf "${FFMPEG_DIR}"
  exit 1
fi
export PKG_CONFIG_LIBDIR=${LOCAL_PATH}:${OPENSSL_PREBUILT}/dist-${ABI}/lib/pkgconfig:${LIBXML2_PC_DIR}

./configure --cross-prefix="${CROSS_PREFIX}-" \
            --cc="${CROSS_DIR}/bin/${CLANG_TRIPLET}${ANDROID_API}-clang" \
            --nm="${CROSS_DIR}/bin/llvm-nm" \
            --ar="${CROSS_DIR}/bin/llvm-ar" \
            --ranlib="${CROSS_DIR}/bin/llvm-ranlib" \
            --strip="${CROSS_DIR}/bin/llvm-strip" \
            --pkg-config=pkg-config \
	    --pkg-config-flags="--static" \
            --sysroot="${CROSS_DIR}/sysroot" --sysinclude="${CROSS_DIR}/sysroot/usr/include" \
            --enable-cross-compile --target-os=android \
            --prefix="${PREBUILT_DIR}/dist-${FLAVOR}-${ABI}" \
            --arch="${ARCH}" ${ARCH_CONFIG_OPT} \
            --extra-cflags="${ARCH_CFLAGS} -fPIC -fPIE -DPIC -I${DAV1D_DIR}/dav1d/include -I${DAV1D_PREBUILT}/include -I${DAV1D_PREBUILT}/include/dav1d -I${OPUS_PREBUILT}/include -I${OPUS_PREBUILT}/include/opus -I${OPUS_DIR}/opus/include -I${OPENSSL_PREBUILT}/dist-${ABI}/include -I${LIBMYSOFA_PREBUILT}/include -I${LIBXML2_PREBUILT}/include" \
            --extra-ldflags="${ARCH_LDFLAGS} -fPIE -pie -L${DAV1D_LIB} -L${OPUS_LIB} -L${OPENSSL_LIB} -L${LIBMYSOFA_LIB} -L${LIBXML2_LIB}" \
            --enable-shared --disable-static --disable-symver --disable-doc \
            ${CONFIG_LIBAV} > "${PREBUILT_DIR}/dist-${FLAVOR}-${ABI}/configure.log"
make -j${CORES} install

popd

rm -Rf "${FFMPEG_DIR}"
