#!/bin/bash -e

. ../../include/depinfo.sh
. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $build
	exit 0
else
	exit 255
fi

unset CC CXX
meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	-Dvulkan=enabled -Ddemos=false -Dshaderc=enabled -Dlcms=enabled

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

# add missing library for static linking
# this isn't "-lstdc++" due to a meson bug: https://github.com/mesonbuild/meson/issues/11300
${SED:-sed} '/^Libs:/ s|$| -lc++|' "$prefix_dir/lib/pkgconfig/libplacebo.pc" -i

# Install Vulkan 1.4 headers so mpv can find them.
#
# mpv v0.42.0 requires `vulkan >= 1.4.309`, but the NDK sysroot only ships
# 1.3.275 (VK_HEADER_VERSION 275) and provides no vulkan.pc — upgrading the NDK
# does not help (r28c is also 275). libplacebo vendors Vulkan-Headers as a
# submodule, which is new enough; expose it to mpv's build here, since
# libplacebo is built before mpv (see dep_mpv in depinfo.sh).
#
# Both steps are needed:
#   (1) vulkan.pc lets meson's `dependency('vulkan', version: ...)` pass.
#   (2) The headers must also land in prefix/include, because the actual
#       compilation uses NDK clang's --sysroot, and sysroot/usr/include takes
#       precedence over -I. Without this, configure passes but the build still
#       reads the sysroot's 1.3.275 and fails on
#       VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_SUBGROUP_ROTATE_FEATURES_KHR.
#
# The whole include/ tree is mirrored, not just vulkan/*.h: vulkan_core.h
# includes "vk_video/vulkan_video_codec_av1std.h".
VH="$(pwd)/3rdparty/Vulkan-Headers/include"
if [ -f "$VH/vulkan/vulkan_core.h" ]; then
	VKVER=$(grep -m1 'VK_HEADER_VERSION ' "$VH/vulkan/vulkan_core.h" | awk '{print $3}')
	echo "Vulkan-Headers: VK_HEADER_VERSION=$VKVER"
	if [ "${VKVER:-0}" -lt 309 ]; then
		echo "ERROR: Vulkan-Headers $VKVER is older than the 309 mpv v0.42.0 requires" >&2
		exit 1
	fi
	mkdir -p "$prefix_dir/usr/local/include"
	cp -rf "$VH/vulkan" "$prefix_dir/usr/local/include/"
	cp -rf "$VH/vk_video" "$prefix_dir/usr/local/include/"
	mkdir -p "$prefix_dir/usr/local/lib/pkgconfig"
	cat >"$prefix_dir/usr/local/lib/pkgconfig/vulkan.pc" <<PCEOF
prefix=$prefix_dir/usr/local/include
includedir=\${prefix}

Name: vulkan
Description: Vulkan headers (from libplacebo 3rdparty Vulkan-Headers)
Version: 1.4.$VKVER
Libs: -lvulkan
Cflags: -I\${prefix}
PCEOF
	# Fail early rather than at mpv's compile step.
	if ! grep -q SHADER_SUBGROUP_ROTATE "$prefix_dir/usr/local/include/vulkan/vulkan_core.h"; then
		echo "ERROR: installed vulkan_core.h lacks SHADER_SUBGROUP_ROTATE" >&2
		exit 1
	fi
	if [ ! -f "$prefix_dir/usr/local/include/vk_video/vulkan_video_codec_av1std.h" ]; then
		echo "ERROR: vk_video/vulkan_video_codec_av1std.h missing (vulkan_core.h needs it)" >&2
		exit 1
	fi
	echo "Installed Vulkan 1.4.$VKVER headers and vulkan.pc"
else
	echo "ERROR: libplacebo 3rdparty/Vulkan-Headers not found at $VH" >&2
	echo "       download-deps.sh should have run 'git submodule update --init --recursive'" >&2
	exit 1
fi