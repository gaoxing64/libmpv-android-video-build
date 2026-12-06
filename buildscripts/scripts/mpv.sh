#!/bin/bash -e

. ../../include/depinfo.sh
. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$ndk_suffix
	exit 0
else
	exit 255
fi

unset CC CXX # meson wants these unset

sed -i -e "s/meson.build_options()/''/" meson.build

# -Dc_link_args=-Wl,--no-as-needed 是必需的：
# meson 在 --prefer-static 下自动加 -Wl,--as-needed，而 mpv 的 Vulkan 符号
# 由静态库 libplacebo.a 引用，libmpv.so 自身 .o 不直接引用 → libvulkan.so
# 被判定"未使用"而从 NEEDED 丢弃 → vkCreateAndroidSurfaceKHR 等 5 个符号
# 保持未定义 → Android 端 System.loadLibrary("mpv") 失败。
# 注意不能用 LDFLAGS 环境变量：--cross-file 会覆盖它。
meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	--strip \
	--prefer-static \
	--default-library shared \
	-Dgpl=false \
	-Dlibmpv=true \
	-Dbuild-date=false \
 	-Dlua=enabled \
 	-Dcplayer=false \
	-Diconv=disabled \
	-Dvulkan=enabled \
 	-Dmanpage-build=disabled \
 	-Dc_link_args=-Wl,--no-as-needed

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

ln -sf "$prefix_dir"/lib/libmpv.so "$native_dir"
