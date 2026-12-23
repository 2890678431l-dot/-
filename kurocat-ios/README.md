# 打字小猫（iOS）

App 本体 + 自定义键盘扩展。小猫趴在键盘上方，用这个键盘打字时双爪交替敲、尾巴摇，停打眨眼歪头，点小猫会眯眼生气。皮肤：小黑猫 / 大橘猫 / 布偶猫，键盘右上角点「换猫」换（v1.0.1 起不用 App Group：自签证书描述文件里通常没有这个权限，扩展带 App Group 授权会被系统加载时杀掉，表现为切不过去弹回系统键盘）。

- Bundle ID：`com.kurocat.ios`，键盘扩展 `com.kurocat.ios.keyboard`
- iOS 16+，iPhone 竖屏
- v1.1 外观和体验按 iOS 系统拼音 26 键靠：系统配色键帽、按下放大气泡、候选栏+展开、空格选首选、回车上拼音串、删除长按连删、拼音串下划线（marked text）。词库约 700 条（单字+常用词+简拼+分词组句，如 nh=你好、woaini=我爱你），带本机选词频次学习；没有云联想和整句智能纠错，不是系统输入法，长句可点地球键切回系统拼音
- iOS 不允许悬浮窗、也监听不到别的 App 打字，所以小猫只能趴在键盘上方，不能飘在聊天界面上
- 不需要 App Group、不需要允许完全访问，普通自签证书即可
- 启用：设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → 打字小猫（不用开允许完全访问）
- v1.1.1 修复键盘切换崩溃：v1.1.0 在 addRow 里给未加入视图层级的按键激活跨视图宽度约束，加载即抛 NSException（.ips 栈：NSLayoutConstraint _setActive ← addRow ← rebuildKeys ← viewDidLoad）；改纯 frame 手算布局，键盘内不再用 AutoLayout 排键
- 编译：Codemagic 选 workflow「Build TypingCat unsigned IPA」，产物 TypingCat.zip，下载解压出 TypingCat.ipa 导入全能签，不要改名
- v1.3.0 默认猫换成老大家的奶油金长毛猫照片抠图（透明底 cat.png，320px 级、约 38KB，键盘扩展内存友好），皮肤名「我家猫」，打字整猫上下颠+左右歪、点猫压扁回弹；小黑猫/大橘猫/布偶猫仍在「换猫」里。App 图标同为这只猫（1024 正方形、猫脸居中、奶油色干净背景）。cat.png 和图标 PNG 不直接推仓，走 cat.b64 / icon.b64，Codemagic 编译前 base64 还原
