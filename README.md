# 指令魔方（原生 iOS 版）

Swift + WKWebView 原生工程，界面是 bundle 内的 `index.html`（离线内嵌），
JS 通过 `window.webkit.messageHandlers.cube.postMessage(kind)` 触发震动
（light / medium / heavy / success / error / selection），数据存 localStorage
（`WKWebsiteDataStore.default()`，关 App 不丢）。

- Bundle ID：`com.zhilingmofang.ios`
- 显示名：指令魔方
- 版本：1.2.0
- 最低系统：iOS 15

## 怎么出 IPA（GitHub Actions 免费云编译）

本地没有 Mac 也能编：把这个目录推到 GitHub 公开仓库，Actions 会在
macOS runner 上用 Xcode 编译出未签名 IPA。

1. 在 GitHub 新建一个公开仓库（Public，公开仓库 Actions 免费）。
2. 把本目录所有文件推上去（注意 `.github/workflows/build-ipa.yml`
   必须在仓库根目录下，不要多套一层文件夹）。
3. 推完后打开仓库的 **Actions** 页，会自动跑 "Build unsigned IPA"；
   没自动跑就点它 → **Run workflow** 手动跑。
4. 跑绿后点进这次运行记录，页面底部 **Artifacts** 里下载
   `InstructionCube-unsigned-ipa`，解压得到 `InstructionCube-unsigned.ipa`。

## 签名安装（全能签）

1. 先卸载手机上旧的指令魔方。
2. 把 `InstructionCube-unsigned.ipa` 传到手机，导入全能签。
3. 用自己的证书签名安装（Bundle ID 保持 `com.zhilingmofang.ios` 即可，
   全能签改了也没关系）。
4. 装好打开，界面和网页版一样，数据存在 App 本地。

## 改界面

改 `InstructionCube/index.html` 后重新推送，Actions 会自动出新包；
记得同步改 `MARKETING_VERSION`（在 project.pbxproj 里，当前 1.2.0）。
