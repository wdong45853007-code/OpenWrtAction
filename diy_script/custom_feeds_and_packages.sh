#!/bin/bash

# feeds扩展内容
export repos=(
  "src-git passwall_packages https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git;main"
  "src-git passwall https://github.com/Openwrt-Passwall/openwrt-passwall.git;main"
  "src-git passwall2 https://github.com/Openwrt-Passwall/openwrt-passwall2.git;main"
  "src-git helloworld https://github.com/fw876/helloworld;master"
  "src-git OpenClash https://github.com/vernesong/OpenClash;master"
  "src-git ghfu https://github.com/smallprogram/openwrt-ghfu.git;main"
  "src-git accesspolicycontroller https://github.com/smallprogram/openwrt-access-policy-controller.git;main"
  "src-git kenzo https://github.com/kenzok8/openwrt-packages.git;master"
  "src-git small https://github.com/kenzok8/small.git;master"
  "src-git istore https://github.com/istoreos/istore.git;main"
)

# 从 kenzok8/jell 稀疏克隆单个包目录（jell 体积大、与现有 feeds 重名包多，只取需要的目录）
jell_sparse_clone() {
    local dir="$1"
    local tmp
    tmp=$(mktemp -d)
    if ! git clone --depth 1 --filter=blob:none --sparse -q https://github.com/kenzok8/jell.git "$tmp/jell"; then
        echo "WARN: clone kenzok8/jell 失败，跳过 $dir"
        rm -rf "$tmp"
        return 1
    fi
    git -C "$tmp/jell" sparse-checkout set "$dir" >/dev/null 2>&1
    if [ -d "$tmp/jell/$dir" ]; then
        rm -rf "${path}${dir}"
        cp -a "$tmp/jell/$dir" "${path}${dir}"
        echo "已从 kenzok8/jell 追加: $dir"
    else
        echo "WARN: kenzok8/jell 中不存在 $dir"
    fi
    rm -rf "$tmp"
}

# 自定义软件包列表
clone_custom_packages () {
    local path="package/custom_packages/"

    if [ "$GITHUB_ACTIONS" = "true" ] && [ -n "$GITHUB_RUN_ID" ] && [ -n "$GITHUB_WORKFLOW" ]; then
        PATCHES_SRC_DIR="$GITHUB_WORKSPACE"
    else
        PATCHES_SRC_DIR="../OpenWrtAction"
    fi


    rm -rf ${path}
    mkdir -p ${path}

    # 主题
# [已移除主题]     git clone https://github.com/itsmaiGe/luci-theme-7dollar.git ${path}luci-theme-7dollar
    
# [已移除主题]     git clone https://github.com/jerrykuku/luci-theme-argon.git ${path}luci-theme-argon

# [已移除主题]     git clone https://github.com/mrjoechen/luci-theme-carbon.git ${path}luci-theme-carbon

# [已移除主题]     git clone https://github.com/sirpdboy/luci-theme-kucat.git ${path}luci-theme-kucat
# [已移除主题]     git clone https://github.com/sirpdboy/luci-app-kucat-config.git ${path}luci-app-kucat-config

# [已移除主题]     git clone https://github.com/eamonxg/luci-theme-aurora.git ${path}luci-theme-aurora

# [已移除主题]     git clone https://github.com/derisamedia/luci-theme-arwi.git ${path}luci-theme-arwi

# [已移除主题]     git clone https://github.com/derisamedia/luci-theme-alpha.git ${path}luci-theme-alpha
# [已移除主题]     git clone https://github.com/animegasan/luci-app-alpha-config.git ${path}luci-app-alpha-config

# [已移除主题]     git clone https://github.com/AngelaCooljx/luci-theme-material3.git ${path}luci-theme-material3

# [已移除主题]     git clone https://github.com/anothaDev/luci-theme-vantage.git ${path}luci-theme-vantage


    # git clone https://github.com/hakureiyuyuko/luci-theme-ctmodem.git ${path}luci-theme-ctmodem
    # 该主题 Makefile 使用相对路径 ../../luci.mk, 在 package/custom_packages 下无法找到, 改为 feeds 中的路径
    # sed -i 's#^include[[:blank:]]\+\.\./\.\./luci\.mk#include $(TOPDIR)/feeds/luci/luci.mk#' "${path}luci-theme-ctmodem/luci-theme-ctmodem/Makefile"

    git clone https://github.com/sbwml/luci-app-mosdns -b v5 ${path}mosdns

    git clone https://github.com/sirpdboy/netspeedtest.git ${path}netspeedtest

    # git clone https://github.com/pymumu/openwrt-smartdns.git ${path}openwrt-smartdns
    git clone https://github.com/pymumu/luci-app-smartdns.git ${path}luci-app-smartdns

    git clone -b v0.12.12 --single-branch https://github.com/timsaya/openwrt-bandix.git ${path}openwrt-bandix
    git clone https://github.com/timsaya/luci-app-bandix.git ${path}luci-app-bandix

    git clone https://github.com/timsaya/openwrt-bandix-plus.git ${path}openwrt-bandix-plus
    git clone https://github.com/timsaya/luci-app-bandix-plus.git ${path}luci-app-bandix-plus
    
    # git clone https://github.com/destan19/OpenAppFilter.git ${path}OpenAppFilter

    

    # sed -i '/^[\t ]*PKG_VERSION:=/ s/\(PKG_VERSION:= *\)[^0-9.]*\([0-9.]*\)[^0-9.]*/\1\2/' "${path}luci-theme-alpha-reborn/Makefile"
# [已移除主题]     sed -i '/^[\t ]*PKG_VERSION:=/ s/\(PKG_VERSION:= *\)[^0-9.]*\([0-9.]*\)[^0-9.]*/\1\2/' "${path}luci-theme-alpha/Makefile"

    
    local target="luci.main.mediaurlbase="

    echo "开始全量扫描并注释目标字符串, 取消主题自动设置为默认主题..."
    # 1. 扫描所有 Makefile 文件
    # 2. 扫描所有 uci-defaults 目录下的文件
    find "$path" -type f \( -name "Makefile" -o -path "*/etc/uci-defaults/*" \) | while read -r file; do
        
        # 这里的 grep 需要更宽松，因为 Makefile 里的行首可能是 Tab 或者是脚本定义的起始
        if grep -q "$target" "$file"; then
            echo "命中目标: $file"
            
            # 针对 Makefile 的特殊处理：
            # Makefile 里的 postrm 脚本行首通常会有空格或 Tab
            # 我们直接匹配包含 target 的行，并在该行非空字符前加 #
            # 使用 [[:blank:]]* 兼容 Tab 和空格
            sed -i "/$target/s/^\([[:blank:]]*\)\([^#[:blank:]]\)/\1# \2/" "$file"
        fi
    done

    echo "注释处理完成。"
    #-------------------------------------------设置默认主题------------------------------------------
    # 1. 确保构建根目录下的自定义文件路径存在
    mkdir -p files/etc/uci-defaults
    # 2. 将主题设置脚本写入到 zz-set-default-theme 文件中
    # 这里的文本必须全部顶格写，防止 #!/bin/sh 前面产生空格
cat << "EOF" > files/etc/uci-defaults/zz-set-default-theme
#!/bin/sh

# 强制覆写节点，不判断任何条件，设置默认主题

# 设置默认主题为 Argon
# uci set luci.themes.Argon=/luci-static/argon
# uci set luci.main.mediaurlbase=/luci-static/argon
# uci commit luci

# 设置默认主题为 vantage
# uci set luci.themes.Vantage=/luci-static/vantage
# uci set luci.main.mediaurlbase=/luci-static/vantage
# uci commit luci

# 强制 LuCI 默认语言为简体中文（iStore 前端语言仍跟随浏览器）
uci set luci.main.lang='zh_cn'
uci commit luci

exit 0
EOF

    # 3. 赋予可执行权限（否则不会在开机执行）
    chmod +x files/etc/uci-defaults/zz-set-default-theme

    echo "默认主题设置已生成！"
    #-------------------------------------------end设置默认主题------------------------------------------

    # 上游 LEDE 已删除的 LuCI 面板，从 kenzok8/jell 稀疏取回
    # LEDE 24.10 已移除 Turbo ACC 应用（fw4 时代改由防火墙页面的流量分载 + fullcone 承担），从 jell 取回面板
    jell_sparse_clone luci-app-turboacc
    jell_sparse_clone luci-app-socat
    # jell_sparse_clone luci-app-verysync   # 已取消编译，不再拉源码
    jell_sparse_clone luci-app-v2ray-server
}
