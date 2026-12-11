#!/bin/sh
set -eu
: "${APELIN_PACKAGE_DIR:?run through apelin_project_build}"
: "${APELIN_PROJECT_ROOT:?}" "${APELIN_BOOTSTRAP:?}" "${APELIN_ARCHITECTURE:?}"
: "${APELIN_BUILD_ID:?}" "${TMPDIR:?}" "${APELIN_CONFIGURATION:?}"
: "${APELIN_PREFIX?}"
. ./Packaging/identity.conf
: "${PACKAGE_ID:?}" "${PACKAGE_VERSION:?}" "${PACKAGE_NAME:?}" "${PACKAGE_AUTHOR:?}"
case "$PACKAGE_ID" in *[!a-z0-9.+-]*|'') echo 'Invalid package ID' >&2; exit 2;; esac
case "$APELIN_BOOTSTRAP" in
    roothide) arches='arm64e'; define='APELIN_BOOTSTRAP_ROOTHIDE'; hooklib='roothide'; rpath='@loader_path/.jbroot/usr/lib';;
    rootless) arches='arm64 arm64e'; define='APELIN_BOOTSTRAP_ROOTLESS'; hooklib='rootless'; rpath='/var/jb/Library/Frameworks';;
    *) echo 'Unsupported bootstrap' >&2; exit 2;;
esac
stage="$(mktemp -d "${TMPDIR:?}stage.XXXXXX")"
trap 'rm -rf -- "${stage:?}"' EXIT HUP INT TERM
work="${stage:?}/work"
root="${stage:?}/root"
mkdir -p "$work" "$root"
opt='-O0'
diagnostics=1
if [ "$APELIN_CONFIGURATION" = release ]; then opt='-O2'; diagnostics=0; fi
# Compile from the temporary working directory with relative output paths. Source
# paths use Apelin's real project root, not a bootstrap shell's realpath output.
(
    cd "$work"
    for arch in $arches; do
        clang -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fblocks -fvisibility=hidden -g "$opt" \
            -Wall -Wextra -Werror=unguarded-availability-new -Wno-unused-parameter -DQT_DIAGNOSTICS="$diagnostics" \
            -I "$APELIN_PROJECT_ROOT/Vendor/include" -I "$APELIN_PROJECT_ROOT/Sources" "-D${define}=1" \
            "-DAPELIN_PACKAGE_ID=\"${PACKAGE_ID}\"" "-DAPELIN_BUILD_ID=\"${APELIN_BUILD_ID}\"" "-DQT_PACKAGE_VERSION=\"${PACKAGE_VERSION}\"" \
            -dynamiclib -install_name '@rpath/QuickTimeFestival.dylib' \
            "$APELIN_PROJECT_ROOT/Sources/Tweak.m" "$APELIN_PROJECT_ROOT/Sources/QTCapsule.m" \
            "$APELIN_PROJECT_ROOT/Sources/QTSettings.m" "$APELIN_PROJECT_ROOT/Sources/QTNetworkMeter.m" "$APELIN_PROJECT_ROOT/Sources/QTDeviceInfo.m" \
            "$APELIN_PROJECT_ROOT/Sources/QTFestival.m" "$APELIN_PROJECT_ROOT/Sources/QTDiagnostics.m" "$APELIN_PROJECT_ROOT/Sources/QTWeather.m" "$APELIN_PROJECT_ROOT/Sources/QTStatusBarClock.m" \
            -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
            -L "$APELIN_PROJECT_ROOT/Vendor/lib/$hooklib" -lsubstrate -Wl,-rpath,"$rpath" \
            -o "QuickTimeFestival-${arch}.dylib"
        clang -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fblocks -fvisibility=hidden -g "$opt" \
            -Wall -Wextra -Werror=unguarded-availability-new -Wno-unused-parameter -DQT_DIAGNOSTICS="$diagnostics" \
            -I "$APELIN_PROJECT_ROOT/Vendor/include" -I "$APELIN_PROJECT_ROOT/Sources" "-D${define}=1" \
            "-DAPELIN_PACKAGE_ID=\"${PACKAGE_ID}\"" "-DAPELIN_BUILD_ID=\"${APELIN_BUILD_ID}\"" "-DQT_PACKAGE_VERSION=\"${PACKAGE_VERSION}\"" \
            -bundle "$APELIN_PROJECT_ROOT/Sources/RootListController.m" "$APELIN_PROJECT_ROOT/Sources/QTFestival.m" "$APELIN_PROJECT_ROOT/Sources/QTDiagnostics.m" \
            -framework Foundation -framework UIKit -F "$APELIN_PROJECT_ROOT/Vendor" -framework Preferences \
            -o "QuickTimeFestivalPrefs-${arch}"
    done
    if [ "$APELIN_BOOTSTRAP" = rootless ]; then
        lipo -create QuickTimeFestival-arm64.dylib QuickTimeFestival-arm64e.dylib -output QuickTimeFestival.dylib
        lipo -create QuickTimeFestivalPrefs-arm64 QuickTimeFestivalPrefs-arm64e -output QuickTimeFestivalPrefs
    else
        cp QuickTimeFestival-arm64e.dylib QuickTimeFestival.dylib
        cp QuickTimeFestivalPrefs-arm64e QuickTimeFestivalPrefs
    fi
    ldid -S QuickTimeFestival.dylib
    ldid -S QuickTimeFestivalPrefs
)
mkdir -p "${root:?}${APELIN_PREFIX}/Library/MobileSubstrate/DynamicLibraries" \
    "${root:?}${APELIN_PREFIX}/Library/PreferenceBundles/QuickTimeFestivalPrefs.bundle" \
    "${root:?}${APELIN_PREFIX}/Library/PreferenceLoader/Preferences" "${root:?}/DEBIAN"
tweak="${root:?}${APELIN_PREFIX}/Library/MobileSubstrate/DynamicLibraries/QuickTimeFestival.dylib"
bundle="${root:?}${APELIN_PREFIX}/Library/PreferenceBundles/QuickTimeFestivalPrefs.bundle"
cp "${work:?}/QuickTimeFestival.dylib" "${tweak:?}"
cp "${work:?}/QuickTimeFestivalPrefs" "${bundle:?}/QuickTimeFestivalPrefs"
cp Packaging/QuickTimeFestival.plist "${root:?}${APELIN_PREFIX}/Library/MobileSubstrate/DynamicLibraries/QuickTimeFestival.plist"
cp Packaging/entry.plist "${root:?}${APELIN_PREFIX}/Library/PreferenceLoader/Preferences/QuickTimeFestival.plist"
sed -e "s/@PACKAGE_ID@/${PACKAGE_ID}/g" -e "s/@VERSION@/${PACKAGE_VERSION}/g" Resources/Root.plist.in > "${bundle:?}/Root.plist"
sed -e "s/@PACKAGE_ID@/${PACKAGE_ID}/g" -e "s/@VERSION@/${PACKAGE_VERSION}/g" Resources/Tools.plist.in > "${bundle:?}/Tools.plist"
sed -e "s/@PACKAGE_ID@/${PACKAGE_ID}/g" -e "s/@VERSION@/${PACKAGE_VERSION}/g" Resources/Info.plist.in > "${bundle:?}/Info.plist"
cp Resources/icon.png Resources/icon@2x.png Resources/icon@3x.png "${bundle:?}/"
chmod 0755 "${tweak:?}" "${bundle:?}/QuickTimeFestivalPrefs"
cat > "${root:?}/DEBIAN/control" <<EOF
Package: ${PACKAGE_ID}
Version: ${PACKAGE_VERSION}
Architecture: ${APELIN_ARCHITECTURE}
Name: ${PACKAGE_NAME}
Description: 点击状态栏时间查看公历与农历、秒钟、网速、当前及未来三天天气、80项节日与节气倒计时。独立重写版，倒计时不代表调休放假。
Section: Tweaks
Author: ${PACKAGE_AUTHOR}
Maintainer: ${PACKAGE_AUTHOR}
Depends: firmware (>= 16.0), mobilesubstrate | ellekit, preferenceloader
Conflicts: com.zhuifeng.dateinfo
EOF
# No respring or system changes in maintainer scripts. Activation is separate.
dpkg-deb -b --root-owner-group "${root:?}" "${APELIN_PACKAGE_DIR:?}/${PACKAGE_ID}_${PACKAGE_VERSION}_${APELIN_ARCHITECTURE}.deb"
