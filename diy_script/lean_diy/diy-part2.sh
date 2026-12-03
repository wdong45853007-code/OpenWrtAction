#!/bin/bash
#
# Copyright (c) 2019-2025 SmallProgram <https://github.com/smallprogram>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#
# https://github.com/smallprogram/OpenWrtAction
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#

# Add patches
if [ "$GITHUB_ACTIONS" = "true" ] && [ -n "$GITHUB_RUN_ID" ] && [ -n "$GITHUB_WORKFLOW" ]; then
    PATCHES_SRC_DIR="$GITHUB_WORKSPACE"
else
    PATCHES_SRC_DIR="../OpenWrtAction"
fi


#------------------------------------------------------移植包------------------------------------------------------------

# 用仓库内置的 0.107.25 版 adguardhome / luci-app-adguardhome 替换 kenzo feed 同名包
rm -rf ./feeds/kenzo/adguardhome ./feeds/kenzo/luci-app-adguardhome
mkdir -p package/custom_packages
cp -a $PATCHES_SRC_DIR/diy_script/custom_packages/adguardhome package/custom_packages/
cp -a $PATCHES_SRC_DIR/diy_script/custom_packages/luci-app-adguardhome package/custom_packages/

#-------------------------------------------------------end 移植包--------------------------------------------------------


#-----------------------------------------------修改脚本------------------------------------------------------------
# rm appfilter
rm -rf ./feeds/packages/net/open-app-filter

# Modify default IP
# 新行：默认 LAN IP = 192.168.10.1
sed -i 's/192.168.1.1/192.168.10.1/g' package/base-files/files/bin/config_generate


# Modify default passwd
sed -i '/$1$V4UetPzk$CYXluq4wUazHjmCDBCqXF./ d' package/lean/default-settings/files/zzz-default-settings

# inject download package
mkdir -p dl
cp -a $PATCHES_SRC_DIR/library/* ./dl/

# inject world-50m.json to banip data
mkdir -p ./feeds/luci/applications/luci-app-banip/htdocs/luci-static/resources/view/banip/
cp -a $PATCHES_SRC_DIR/diy_script/custom_packages/banip/world-50m.json ./feeds/luci/applications/luci-app-banip/htdocs/luci-static/resources/view/banip/

# --- Modify SSH Configuration (Dropbear -> 2222, OpenSSH -> 22) ---

# 1. 确保 files 目录存在 (在 OpenWrt 源码根目录下)
mkdir -p files/etc/uci-defaults

# 2. 生成首次启动脚本
cat << 'EOF' > files/etc/uci-defaults/99-custom-ssh-config
#!/bin/sh

# --- 1. 停止服务 ---
# 先停掉 Dropbear，确保它彻底释放 22 端口
# (在首次启动脚本中执行这步是安全的，不会导致用户掉线，因为此时还没人登录)
/etc/init.d/dropbear stop
/etc/init.d/sshd stop 2>/dev/null  # 加上这句以防万一 sshd 已经尝试自启

# --- 2. 配置 Dropbear (UCI) ---
# 将 Dropbear 端口移至 2222
uci set dropbear.@dropbear[0].Port='2222'
uci commit dropbear

# --- 3. 配置 OpenSSH (sshd_config) ---
SSHD_CONFIG="/etc/ssh/sshd_config"
if [ -f "$SSHD_CONFIG" ]; then
    # 允许 Root 登录
    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$SSHD_CONFIG"
    # 显式指定端口 22
    sed -i 's/^#*Port.*/Port 22/' "$SSHD_CONFIG"
fi

# --- 4. 同步密钥 (可选) ---
# mkdir -p /root/.ssh
# if [ ! -L /root/.ssh/authorized_keys ]; then
#     [ -f /root/.ssh/authorized_keys ] && mv /root/.ssh/authorized_keys /root/.ssh/authorized_keys.bak
#     ln -s /etc/dropbear/authorized_keys /root/.ssh/authorized_keys
# fi

# --- 5. 按顺序启动服务 ---

# 第一步：启动 Dropbear
# 此时配置已生效，它会乖乖去占 2222，绝对不会碰 22
/etc/init.d/dropbear start

# 第二步：启动 OpenSSH
# 此时 22 端口绝对是空闲的，OpenSSH 可以顺利接管
/etc/init.d/sshd enable
/etc/init.d/sshd start

exit 0
EOF

# 3. 赋予脚本执行权限
chmod +x files/etc/uci-defaults/99-custom-ssh-config

# --- End Modify SSH Configuration ---

#------------------------------------------------end 修改脚本-------------------------------------------------------

# 修复 libtirpc 1.3.3 在新版 gcc 下 host 编译报 conflicting types（补 -std=c99）
if [ -f feeds/packages/libs/libtirpc/Makefile ]; then
  grep -q 'std=c99' feeds/packages/libs/libtirpc/Makefile || \
    sed -i 's/HOST_CFLAGS += -DGQ/HOST_CFLAGS += -DGQ -std=c99/' feeds/packages/libs/libtirpc/Makefile
fi

#------------------------------------------------ OpenClash 内核预置 ---------------------------------------------------
# 编译期就把 meta 内核打进镜像，刷完不用再点"更新核心"（国内直连 GitHub 下载基本必失败）
OPENCLASH_CORE_DIR="files/etc/openclash/core"
if [ -n "$(find ./feeds ./package -maxdepth 5 -type d -name 'luci-app-openclash' 2>/dev/null | head -1)" ]; then
    mkdir -p "$OPENCLASH_CORE_DIR"
    core_ok=false
    for u in \
        "https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-amd64.tar.gz" \
        "https://github.com/vernesong/OpenClash/raw/core/master/meta/clash-linux-amd64.tar.gz" \
        "https://ghfast.top/https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-amd64.tar.gz"; do
        echo "Downloading OpenClash meta core: $u"
        if curl -fsSL --retry 2 --connect-timeout 20 -m 300 "$u" -o /tmp/oc-core.tar.gz; then
            core_ok=true
            break
        fi
        echo "  -> failed, try next mirror"
    done
    if $core_ok; then
        tar -xzf /tmp/oc-core.tar.gz -C "$OPENCLASH_CORE_DIR" 2>/dev/null
        [ -f "$OPENCLASH_CORE_DIR/clash" ] && mv -f "$OPENCLASH_CORE_DIR/clash" "$OPENCLASH_CORE_DIR/clash_meta"
        chmod +x "$OPENCLASH_CORE_DIR/clash_meta" 2>/dev/null
        echo "OpenClash meta core ready: $(ls -lh "$OPENCLASH_CORE_DIR/clash_meta" 2>/dev/null | awk '{print $5}')"
    else
        echo "!! WARN: OpenClash core download failed, image will ship without core"
    fi
    rm -f /tmp/oc-core.tar.gz
fi
#-------------------------------------------- end OpenClash 内核预置 -------------------------------------------------


#------------------------------------------------ 默认配置预置 -------------------------------------------------------
# Netdata 默认只绑 127.0.0.1，LuCI 的仪表盘是浏览器直连 19999，会一直"连接失败"
if [ -f ./feeds/packages/admin/netdata/files/netdata.init ] || [ -d ./feeds/packages/admin/netdata ] || find ./package ./feeds -maxdepth 4 -type d -name netdata 2>/dev/null | grep -q .; then
cat << 'EOF' > files/etc/uci-defaults/99-custom-defaults
#!/bin/sh
# Netdata: 允许局域网访问 19999
[ -f /etc/netdata/netdata.conf ] && sed -i -E 's/^[[:space:]]*bind to = 127\.0\.0\.1/bind to = */' /etc/netdata/netdata.conf
# ServerChan: 默认启用服务
if uci -q get serverchan.serverchan >/dev/null 2>&1; then
    uci set serverchan.serverchan.serverchan_enable='1'
    uci commit serverchan
    /etc/init.d/serverchan enable >/dev/null 2>&1
    /etc/init.d/serverchan restart >/dev/null 2>&1
fi
# TurboACC: 默认开启软件流量分载
# 注意：软件分载与"全锥型 NAT"(fullcone) 在 conntrack 上互斥，
# 如果发现游戏 NAT 类型从 1 掉到 3/4，把下面三行注释掉即可恢复。
if uci -q get turboacc.config >/dev/null 2>&1; then
    uci set turboacc.config.sw_flow='1'
    uci commit turboacc
    /etc/init.d/turboacc restart >/dev/null 2>&1
fi
# PassWall2: 默认启用
if uci -q get 'passwall2.@global[0]' >/dev/null 2>&1; then
    uci set 'passwall2.@global[0].enabled'='1'
    uci commit passwall2
fi
exit 0
EOF
chmod +x files/etc/uci-defaults/99-custom-defaults
echo "已预置 uci-defaults: Netdata 绑 0.0.0.0 / ServerChan 默认启用"
fi
#---------------------------------------------- end 默认配置预置 -----------------------------------------------------
echo "DIY2 is complate!"
