# 打字小猫（iOS）

App 本体 + 自定义键盘扩展。小猫趴在键盘上方，用这个键盘打字时双爪交替敲、尾巴摇，停打眨眼歪头，点小猫会眯眼生气。皮肤：小黑猫 / 大橘猫 / 布偶猫，键盘右上角点「换猫」换（v1.0.1 起不用 App Group：自签证书描述文件里通常没有这个权限，扩展带 App Group 授权会被系统加载时杀掉，表现为切不过去弹回系统键盘）。

- Bundle ID：`com.kurocat.ios`，键盘扩展 `com.kurocat.ios.keyboard`
- iOS 16+，iPhone 竖屏
- 中文是内置简易拼音常用字候选，不是完整拼音输入法；长句点地球键切回系统拼音
- iOS 不允许悬浮窗、也监听不到别的 App 打字，所以小猫只能趴在键盘上方，不能飘在聊天界面上
- 不需要 App Group、不需要允许完全访问，普通自签证书即可
- 启用：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 打字小猫 → 允许完全访问
- 编译：Codemagic 选 workflow「Build TypingCat unsigned IPA」，产物 TypingCat.zip，下载解压出 TypingCat.ipa 导入全能签，不要改名
