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
# SSR+: 订阅过滤剔除「优选域名/XHTTP」等非 WS 节点——这类占位域名节点会被自动切换选中且不可用；
# 同时默认开启故障切换(仅在当前节点探测失败时切换，不追最快)
if uci -q get 'shadowsocksr.@server_subscribe[0]' >/dev/null 2>&1; then
    uci set 'shadowsocksr.@server_subscribe[0].filter_words'='过期/重置/套餐/剩余/网址/QQ群/官网/防失联/回国/优选域名/XHTTP'
    # 无订阅链接：关掉自动更新订阅，避免空订阅/误覆盖节点列表
    uci set 'shadowsocksr.@server_subscribe[0].auto_update'='0'
    uci set 'shadowsocksr.@global[0].enable_switch'='1'
    uci set 'shadowsocksr.@global[0].switch_time'='60'
    uci set 'shadowsocksr.@global[0].switch_timeout'='5'
    uci commit shadowsocksr
fi
# TurboACC: 软件流量分载刻意保持关闭——与 CAKE 整形、全锥 NAT 均互斥；
# 只有需要极限吞吐且放弃 QoS 时才手动 uci set turboacc.config.sw_flow='1'。
# PassWall2 / OpenClash 不默认启用：现网只用 SSR+，多套代理共存会互相抢 nft 规则
exit 0
EOF
chmod +x files/etc/uci-defaults/99-custom-defaults
echo "已预置 uci-defaults: Netdata 绑 0.0.0.0 / ServerChan 默认启用"
fi
#---------------------------------------------- end 默认配置预置 -----------------------------------------------------
#---------------------------------------------- 固件排包 -----------------------------------------------------
# PassWall2 已在本机卸载：实测它的 DNS 接管会把上游套回 chinadns:5334（墙外上游随 SSR+ 停止而死），
# 一开就整网 DNS 断；nftables.sh 还有 "can't create : nonexistent directory" 的 include 生成缺陷。
# 固件层面直接不打包，避免下次刷机又装回来。
if [ -f .config ]; then
	sed -i \
		-e 's/^CONFIG_PACKAGE_luci-app-passwall2=.*/# CONFIG_PACKAGE_luci-app-passwall2 is not set/' \
		-e 's/^CONFIG_PACKAGE_luci-i18n-passwall2-zh-cn=.*/# CONFIG_PACKAGE_luci-i18n-passwall2-zh-cn is not set/' \
		.config
fi
#---------------------------------------------- end 固件排包 -----------------------------------------------------
#---------------------------------------------- DNS 分流(国内/墙外) -----------------------------------------------------
# AdGuardHome 只管国内(带过滤/统计)；墙外域名走 SSR+ 隧道 DNS；chinadns-ng 用 gfwlist + chnroute 判定
cat > /etc/init.d/chinadns-ng <<'CDNG_EOF'
#!/bin/sh /etc/rc.common
# chinadns-ng：国内走 AGH(127.0.0.1:5300)，墙外走隧道 DNS(127.0.0.1:5335)
# 国内判定用自建 nft 表 inet dnssplit（不用 ss_spec，避免 SSR+ 重启时被清掉）
START=96
STOP=90
USE_PROCD=1
PROG=/usr/bin/chinadns-ng
LIST=/etc/chinadns-ng/chnroute.txt
GFW=/etc/chinadns-ng/gfwlist.txt

load_lists() {
	mkdir -p /etc/chinadns-ng
	[ -s /var/etc/ssrplus/china_ssr.txt ] && {
		if [ ! -s "$LIST" ] || [ /var/etc/ssrplus/china_ssr.txt -nt "$LIST" ]; then
			cp /var/etc/ssrplus/china_ssr.txt "$LIST"
		fi
	}
	[ -s "$LIST" ] || wget -qO "$LIST" https://ispip.clang.cn/all_cn.txt 2>/dev/null
	SRC=/tmp/dnsmasq.d/dnsmasq-ssrplus.d/gfw_list.conf
	if [ -s "$SRC" ]; then
		sed -n 's|^server=/\(.*\)/127\.0\.0\.1#5335$|\1|p' "$SRC" | sort -u > "$GFW"
	fi
	[ -s "$GFW" ] || wget -qO "$GFW" https://fastly.jsdelivr.net/gh/YW5vbnltb3Vz/domain-list-community@release/gfwlist.txt 2>/dev/null
	nft list table inet dnssplit >/dev/null 2>&1 || nft add table inet dnssplit
	nft list set inet dnssplit chn_route >/dev/null 2>&1 || \
		nft add set inet dnssplit chn_route '{ type ipv4_addr; flags interval; auto-merge; }'
	nft list set inet dnssplit chn_route6 >/dev/null 2>&1 || \
		nft add set inet dnssplit chn_route6 '{ type ipv6_addr; flags interval; auto-merge; }'
	[ -s "$LIST" ] || return 0
	nft flush set inet dnssplit chn_route 2>/dev/null
	{ echo 'add element inet dnssplit chn_route {'; awk 'NF{printf "%s,", $0}' "$LIST"; echo '}'; } | nft -f - 2>/dev/null
}

start_service() {
	load_lists
	procd_open_instance
	procd_set_param command "$PROG" -b 127.0.0.1 -l 5334 \
		-c 127.0.0.1#5300 \
		-t 127.0.0.1#5335 \
		-g "$GFW" \
		-4 inet@dnssplit@chn_route -6 inet@dnssplit@chn_route6 \
		-N -n --cache 4096 -o 3
	procd_set_param respawn 3600 5 0
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_close_instance
}
CDNG_EOF
chmod +x /etc/init.d/chinadns-ng

cat > /usr/bin/chinadns-watchdog.sh <<'CDWD_EOF'
#!/bin/sh
# DNS 链路看护：5300=AdGuardHome(国内组) 5334=chinadns-ng(分流) 5335=隧道 dns2tcp(墙外)
STAMP=/tmp/dns-wd.stamp
FAIL=/tmp/dns-wd.fail

if ! netstat -ltn 2>/dev/null | grep -q "127.0.0.1:5300"; then
	logger -t dns-wd "AGH 5300 未监听，重启 AdGuardHome"
	/etc/init.d/AdGuardHome restart >/dev/null 2>&1
fi

if ! netstat -ltn 2>/dev/null | grep -q "127.0.0.1:5334"; then
	logger -t dns-wd "chinadns 5334 未监听，重启 chinadns-ng"
	/etc/init.d/chinadns-ng restart >/dev/null 2>&1
fi

ok_tunnel() { nslookup -timeout=2 -port=5335 www.cloudflare.com 127.0.0.1 >/dev/null 2>&1; }

if ok_tunnel; then
	rm -f "$FAIL"
	exit 0
fi

n=$(cat "$FAIL" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$FAIL"

if [ "$n" -ge 2 ]; then
	last=$(cat "$STAMP" 2>/dev/null || echo 0)
	now=$(date +%s)
	if [ $((now - last)) -ge 600 ]; then
		echo "$now" > "$STAMP"
		logger -t dns-wd "隧道 DNS 连续 ${n} 次失败，重启 shadowsocksr"
		echo 0 > "$FAIL"
		/etc/init.d/shadowsocksr restart >/dev/null 2>&1 &
	fi
fi
exit 0
CDWD_EOF
chmod +x /usr/bin/chinadns-watchdog.sh

cat > /etc/uci-defaults/99-dnssplit <<'DNSSPLIT_EOF'
#!/bin/sh
# 首次启动落地 DNS 分流配置：dnsmasq → chinadns-ng → (AGH 国内 | 隧道 墙外)
[ -x /etc/init.d/chinadns-ng ] && /etc/init.d/chinadns-ng enable
uci set dhcp.@dnsmasq[0].noresolv='1'
uci -q delete dhcp.@dnsmasq[0].server
uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5334'
uci commit dhcp

Y=/etc/config/AdGuardHome.yaml
if [ -f "$Y" ]; then
	sed -i 's|^  address: 0.0.0.0:3000|  address: 192.168.10.1:3000|' "$Y"
	awk '/^  bind_hosts:/{print; print "    - 127.0.0.1"; b=1; next} b&&/^    - /{next} b&&!/^    - /{b=0} {print}' "$Y" > /tmp/agh1.tmp && mv /tmp/agh1.tmp "$Y"
	awk '/^  upstream_dns:/{print; print "    - tls://dns.alidns.com"; print "    - tls://dot.pub"; u=1; next} u&&/^    - /{next} u&&!/^    - /{u=0} {print}' "$Y" > /tmp/agh2.tmp && mv /tmp/agh2.tmp "$Y"
	awk '/^  fallback_dns:/{print; print "    - 223.5.5.5"; print "    - 119.29.29.29"; f=1; next} f&&/^    - /{next} f&&!/^    - /{f=0} {print}' "$Y" > /tmp/agh3.tmp && mv /tmp/agh3.tmp "$Y"
fi

grep -q chinadns-watchdog /etc/crontabs/root 2>/dev/null || echo "* * * * * /usr/bin/chinadns-watchdog.sh" >> /etc/crontabs/root
exit 0
DNSSPLIT_EOF
chmod +x /etc/uci-defaults/99-dnssplit
echo "已预置 DNS 分流: chinadns-ng + AGH(国内) + 隧道(墙外)"
#---------------------------------------------- end DNS 分流 -----------------------------------------------------
echo "DIY2 is complate!"

