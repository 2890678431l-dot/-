# 打字小猫（iOS）

App 本体 + 自定义键盘扩展。小猫趴在键盘上方，用这个键盘打字时双爪交替敲、尾巴摇，停打眨眼歪头，点小猫会眯眼生气。皮肤：小黑猫 / 大橘猫 / 布偶猫，在 App 里换，靠 App Group `group.com.kurocat.ios` 同步到键盘。

- Bundle ID：`com.kurocat.ios`，键盘扩展 `com.kurocat.ios.keyboard`
- iOS 16+，iPhone 竖屏
- 中文是内置简易拼音常用字候选，不是完整拼音输入法；长句点地球键切回系统拼音
- iOS 不允许悬浮窗、也监听不到别的 App 打字，所以小猫只能趴在键盘上方，不能飘在聊天界面上
- 签名证书要支持 App Group，皮肤同步才有效；不支持也能装能打字，皮肤可能不同步
- 启用：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 打字小猫 → 允许完全访问
- 编译：Codemagic 选 workflow「Build TypingCat unsigned IPA」，产物 TypingCat.zip，下载解压出 TypingCat.ipa 导入全能签，不要改名
