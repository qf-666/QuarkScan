# 夸克扫描助手（QuarkScan）

一个带悬浮按钮的越狱插件，用来在真机上对比三种会员判定的效果 —— 找出「只去水印、不触发高清黑边」的那一个。

- 包名：`com.axs.quarkscan`
- 注入目标：`com.quark.browser`
- 支持：Rootless / Rootful / Roothide
- SDK 16.5，最低 iOS 14（rootless 15）

## 怎么拿到 deb

Theos 编译需要 macOS + Xcode，本机（iSH）跑不了。两条路，任选：

**A. 用 GitHub Actions（推荐，零配置）**

1. 新建一个空仓库
2. 把本目录全部内容推上去（`git init && git add . && git commit -m init && git push`）
3. 推送到 `main` 分支就会自动触发构建，也可以在 Actions 页手动 Run workflow
4. 跑完在 Releases 里拿 `.deb`

工作流已经内置：`macos-14` + `Xcode 15.4` + `iPhoneOS 16.5 SDK` + roothide/theos，默认只开 rootless。要 rootful 就把 `build.yml` 矩阵里注释掉的那行取消注释。

**B. 本地 macOS 构建**

```sh
export THEOS=~/theos
sh build.sh rootless          # 单个环境
sh build.sh rootful rootless  # 多个
sh build.sh all               # 三个全打
```

产物在 `packages/`，用 `dpkg-deb -I packages/*.deb` 核对。

## 装到手机上

```sh
# Sileo / Zebra 直接安装 deb 即可
# 或命令行
dpkg -i com.axs.quarkscan_*.deb
# 装完注销一次生效（或 killall -9 Quark）
```

装好后进夸克，右上角会出现一个蓝色「扫」字圆钮，可拖动。

## 怎么测

点「扫」，面板里有三个开关：

| 开关 | 对应类方法 | 默认 |
|---|---|---|
| 相机会员位 | `+[CameraUtil isVip]` | 开 |
| 扫描会员位 | `+[QKCameraMemberManager isScanVip]` | 关 |
| 超级会员位 | `+[UCCloudEnterMgr isSuperVipMember]` | 关 |

**测试步骤（关键是每次只动一个）**

1. **只开「相机会员位」** → 扫一张纸 → 看：① 有没有水印 ② 边缘黑不黑
2. 关掉它，**只开「扫描会员位」** → 再扫 → 同样两项
3. 关掉它，**只开「超级会员位」** → 再扫
4. 最后三个全开，确认和之前打补丁的 IPA 表现一致（清晰但带黑边）

每次改完开关，退出扫描页再重新进（钩子读的是快照，页面重建才生效）。

**怎么判断结果**

- 看水印：成图四个角、页面正中偏下，有没有半透明「夸克扫描」字样
- 看黑边：成图左右或上下有灰/黑色带，就是走了原图直传的高清链路（`quality=10`）
- 抓包更准：看 `imgJson` 里 `ext.quality` 是 `"0"` 还是 `"10"`，0 = 本机裁切（干净），10 = 服务端裁切（可能有黑边）

找到「有水印消失、quality 仍是 0」的那个开关，就是最终答案。把结果告诉我，我把插件改成只留那一个，去掉另外两个。

## 调试

设置里的「日志输出」打开后，用 Console.app 或 `log stream | grep QuarkScan` 能看到：

```
[QuarkScan] 悬浮按钮已创建
[QuarkScan] CameraUtil isVip -> YES
[QuarkScan] hookIsVip = 1
```

如果一条都没有，说明插件没注入（检查设备是否 rootless 装了 rootful 包）。

## 工程结构

```
Makefile                    主工程（聚合子工程）
AxsQuarkScanBuild.mk        共享 SDK / TARGET
control                     deb 元信息
AxsQuarkScan.plist          注入过滤器（com.quark.browser）
Hooks/
  AxsQuarkScanMain.xm       三个钩子 + 悬浮按钮 + 面板
Headers/
  AxsQuarkScanPrivate.h     夸克私有类声明
Sources/
  AxsQuarkScanConfig.*      配置快照与通知
  AxsQuarkScanPreferences.h 配置读写（唯一写入入口）
  AxsQuarkScanPaths.h       rootful/rootless/roothide 路径适配
AxsQuarkScanPrefs/          设置面板（Sileo 里点开的那一页）
```

## 说明

- 静态检查已通过（`doctor.py`），但**没有在真机编译验证过** —— 本机没有 iOS SDK
- 钩子的三个类名、方法名都来自夸克 6.1.2 的符号表，换版本后可能失效，失效时日志里不会有「已接管」记录
- 浮动窗口用 `hitTest` 做透明穿透，只有按钮本身吃触摸，不会挡到夸克的操作
