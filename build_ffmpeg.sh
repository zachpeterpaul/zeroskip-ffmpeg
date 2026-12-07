#!/bin/bash
# FFmpeg's WMA decoders for ZeroSkip, built as FFmpeg's licence (LGPL 2.1 or later) asks of an app that uses it
# (https://ffmpeg.org/legal.html): no GPL or non-free parts, linked dynamically, the libraries under their own names,
# and the exact source built published with this script and its configure line (README.md: the public source
# repository). Two dynamic frameworks, libavcodec (the decoders) and libavutil (what they use), each an xcframework
# for the iPhone, the iOS simulator (x86_64 and arm64) and the Mac (x86_64 and arm64, for ZsCheck); and their headers,
# for the shim that calls them (CFfmpeg).
#
#   Tools/build_ffmpeg.sh FFMPEG_TARBALL FRAMEWORKS_DIR HEADERS_DIR
#
# For example, from the repository:
#   Tools/build_ffmpeg.sh ~/zeroskip-ffmpeg-source/ffmpeg-9.1.tar.xz Packages/ZsKit/Frameworks \
#       Packages/ZsKit/Sources/CFfmpeg/ffmpeg
set -euo pipefail

[ $# -eq 3 ] || { sed -n 2,13p "$0"; exit 2; }
TARBALL=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir -p "$2" "$3"
FRAMEWORKS=$(cd "$2" && pwd)
HEADERS=$(cd "$3" && pwd)
WORK=${FFMPEG_WORK:-$(mktemp -d -t zs-ffmpeg)}
VERSION=$(basename "$TARBALL" | sed -E 's/^ffmpeg-(.*)\.tar\.(xz|gz|bz2)$/\1/')
IOS_MIN=17.0
MAC_MIN=14.0

# The configure line: the WMA decoders and nothing else. No --enable-gpl, no --enable-nonfree: LGPL only. No
# autodetected system libraries, no assembly (the decoders take a fraction of a percent of a core without it), shared
# libraries only.
FLAGS=(
    --disable-everything --disable-programs --disable-doc --disable-network --disable-autodetect
    --disable-avdevice --disable-avformat --disable-avfilter --disable-swscale --disable-swresample
    --disable-asm --disable-debug
    --enable-decoder=wmav1,wmav2,wmapro,wmalossless,wmavoice
    --enable-shared --disable-static --enable-pic
    --install-name-dir=@rpath
)

echo "FFmpeg $VERSION in $WORK"
rm -rf "$WORK/src"
mkdir -p "$WORK/src"
tar -xf "$TARBALL" -C "$WORK/src" --strip-components 1

# One build: SLICE SDK ARCH TARGET
build_slice() {
    local slice=$1 sdk=$2 arch=$3 target=$4
    local dir="$WORK/build-$slice" prefix="$WORK/out-$slice"
    rm -rf "$dir" "$prefix"
    mkdir -p "$dir"
    (
        cd "$dir"
        "$WORK/src/configure" --prefix="$prefix" \
            --enable-cross-compile --target-os=darwin --arch="$arch" \
            --cc="$(xcrun --sdk "$sdk" -f clang)" --sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)" \
            --extra-cflags="-target $target" --extra-ldflags="-target $target" \
            "${FLAGS[@]}" > configure.log
        make -j"$(sysctl -n hw.ncpu)" > make.log 2>&1
        make install > install.log 2>&1
    )
    echo "built $slice"
}

build_slice ios        iphoneos        aarch64 arm64-apple-ios$IOS_MIN
build_slice sim-x86_64 iphonesimulator x86_64  x86_64-apple-ios$IOS_MIN-simulator
build_slice sim-arm64  iphonesimulator aarch64 arm64-apple-ios$IOS_MIN-simulator
build_slice mac-x86_64 macosx          x86_64  x86_64-apple-macos$MAC_MIN
build_slice mac-arm64  macosx          aarch64 arm64-apple-macos$MAC_MIN

# A library in a build's output (a link to the versioned file, which cp and lipo follow).
dylib_of() { echo "$WORK/out-$1/lib/$2.dylib"; }

# A framework of one library for one platform: PLATFORM (ios, sim, mac) LIB DYLIB...
make_framework() {
    local platform=$1 lib=$2
    shift 2
    local fw="$WORK/frameworks-$platform/$lib.framework" binary plist id
    rm -rf "$fw"
    if [ "$platform" = mac ]; then
        mkdir -p "$fw/Versions/A/Resources"
        binary="$fw/Versions/A/$lib"
        plist="$fw/Versions/A/Resources/Info.plist"
        id="@rpath/$lib.framework/Versions/A/$lib"
        ln -s A "$fw/Versions/Current"
        ln -s "Versions/Current/$lib" "$fw/$lib"
        ln -s Versions/Current/Resources "$fw/Resources"
    else
        mkdir -p "$fw"
        binary="$fw/$lib"
        plist="$fw/Info.plist"
        id="@rpath/$lib.framework/$lib"
    fi
    if [ $# -gt 1 ]; then lipo -create "$@" -output "$binary"; else cp "$1" "$binary"; fi
    install_name_tool -id "$id" "$binary"
    # libavcodec finds libavutil in its framework, beside it.
    local dep
    for dep in $(otool -L "$binary" | awk '/@rpath\/libavutil\./ { print $1 }' | sort -u); do
        if [ "$platform" = mac ]; then
            install_name_tool -change "$dep" "@rpath/libavutil.framework/Versions/A/libavutil" "$binary"
        else
            install_name_tool -change "$dep" "@rpath/libavutil.framework/libavutil" "$binary"
        fi
    done
    local platforms min_key min
    case $platform in
        ios) platforms=iPhoneOS; min_key=MinimumOSVersion; min=$IOS_MIN ;;
        sim) platforms=iPhoneSimulator; min_key=MinimumOSVersion; min=$IOS_MIN ;;
        mac) platforms=MacOSX; min_key=LSMinimumSystemVersion; min=$MAC_MIN ;;
    esac
    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$lib</string>
    <key>CFBundleIdentifier</key><string>com.zacharypaul.zeroskip.$lib</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$lib</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleSupportedPlatforms</key><array><string>$platforms</string></array>
    <key>$min_key</key><string>$min</string>
</dict>
</plist>
EOF
    codesign --force --sign - "$binary" > /dev/null 2>&1
}

for lib in libavutil libavcodec; do
    make_framework ios "$lib" "$(dylib_of ios $lib)"
    make_framework sim "$lib" "$(dylib_of sim-x86_64 $lib)" "$(dylib_of sim-arm64 $lib)"
    make_framework mac "$lib" "$(dylib_of mac-x86_64 $lib)" "$(dylib_of mac-arm64 $lib)"
    rm -rf "$FRAMEWORKS/$lib.xcframework"
    xcodebuild -create-xcframework -framework "$WORK/frameworks-ios/$lib.framework" \
        -framework "$WORK/frameworks-sim/$lib.framework" -framework "$WORK/frameworks-mac/$lib.framework" \
        -output "$FRAMEWORKS/$lib.xcframework" > /dev/null
    echo "made $lib.xcframework"
done

# The headers of the two libraries, as installed (the same for every slice).
rm -rf "$HEADERS/libavcodec" "$HEADERS/libavutil"
cp -R "$WORK/out-ios/include/libavcodec" "$WORK/out-ios/include/libavutil" "$HEADERS/"

# What was built, from what, and how: beside the frameworks, and in the public source repository.
{
    echo "FFmpeg $VERSION, built by ZeroSkip's Tools/build_ffmpeg.sh on $(date -u +%Y-%m-%d) with $(xcodebuild -version | head -1)."
    echo "Source: $(basename "$TARBALL"), sha256 $(shasum -a 256 "$TARBALL" | cut -d' ' -f1), unmodified."
    echo "Configure flags (every slice; each adds its own --arch, --cc, --sysroot and -target):"
    echo "  ${FLAGS[*]}"
    echo "Licence: LGPL 2.1 or later (COPYING.LGPLv2.1 in the source)."
} > "$FRAMEWORKS/FFMPEG_BUILD.txt"
echo "done: $FRAMEWORKS, $HEADERS"
