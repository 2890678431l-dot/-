import UIKit

/// 打字小猫键盘：小猫趴在键盘上方，打字时双爪跟着敲。
/// 中文是内置简易拼音（常用字候选），不是完整拼音输入法；长句请点地球键切回系统键盘。
@objc(KeyboardViewController)
final class KeyboardViewController: UIInputViewController {
    private let cat = CatView()
    private let candidateBar = UIScrollView()
    private let keysStack = UIStackView()
    private var mode: Mode = .letters
    private var shifted = false
    private var chinese = true
    private var pinyin = ""

    private enum Mode { case letters, numbers }

    // 简易拼音常用字表：拼音 -> 候选字（按常用顺序）
    private static let dict: [String: String] = [
        "a": "啊阿", "ai": "爱哎", "an": "安按", "ba": "把爸吧八", "bai": "百白摆", "ban": "办半班",
        "bang": "帮棒", "bao": "包报抱保", "bei": "被北备", "ben": "本奔", "bi": "比必笔",
        "bian": "边变便", "biao": "表标", "bie": "别", "bing": "病并冰", "bu": "不步部",
        "cai": "才菜财", "can": "参餐", "cao": "草操", "ce": "测", "cha": "茶查差", "chai": "拆",
        "chan": "产", "chang": "长唱常场", "chao": "超朝吵", "che": "车", "chen": "陈晨",
        "cheng": "成程城称", "chi": "吃迟池", "chong": "重冲宠", "chou": "抽愁", "chu": "出初处",
        "chuan": "传穿船", "chuang": "床窗创", "chun": "春纯", "ci": "次此词", "cong": "从聪",
        "cu": "粗", "cui": "催", "cun": "存村", "cuo": "错", "da": "大打达", "dai": "带代待",
        "dan": "但单蛋淡", "dang": "当党", "dao": "到道倒刀", "de": "的得地", "deng": "等登灯",
        "di": "地第弟低", "dian": "点店电", "diao": "掉调", "die": "跌爹", "ding": "定顶订",
        "diu": "丢", "dong": "东动懂冬", "dou": "都斗豆", "du": "读度独肚", "duan": "段断短",
        "dui": "对队", "dun": "顿蹲", "duo": "多躲", "e": "饿额", "en": "嗯", "er": "二儿耳",
        "fa": "发法罚", "fan": "饭反翻烦", "fang": "放房方防", "fei": "飞非费肥", "fen": "分份粉",
        "feng": "风封疯", "fo": "佛", "fou": "否", "fu": "父服福负付", "ga": "尬", "gai": "改该盖",
        "gan": "干赶敢感", "gang": "刚钢", "gao": "高搞告", "ge": "个哥歌格", "gei": "给",
        "gen": "跟根", "geng": "更", "gong": "工公共功", "gou": "够狗购", "gu": "故古股鼓",
        "gua": "挂瓜", "guai": "怪乖", "guan": "关管馆观", "guang": "光广逛", "gui": "贵归鬼规",
        "gun": "滚", "guo": "国过果锅", "ha": "哈", "hai": "还海孩害", "han": "汉喊含寒",
        "hang": "行航", "hao": "好号耗", "he": "和喝何河合", "hei": "黑嘿", "hen": "很狠恨",
        "heng": "横", "hong": "红哄洪", "hou": "后候厚吼", "hu": "胡虎护户糊", "hua": "话花华画滑",
        "huai": "坏怀", "huan": "换还欢环缓", "huang": "黄慌晃", "hui": "会回汇灰", "hun": "混婚",
        "huo": "活火货获", "ji": "几机急记鸡极集", "jia": "家加假价甲", "jian": "见建间件简检",
        "jiang": "将讲奖江降", "jiao": "叫教交角脚较", "jie": "接节姐解借街", "jin": "进今近金紧",
        "jing": "经精景静惊井", "jiong": "囧", "jiu": "就九酒久救", "ju": "句局举具距",
        "juan": "卷捐", "jue": "决觉绝", "jun": "军君俊", "ka": "卡咖", "kai": "开凯", "kan": "看砍",
        "kang": "抗康", "kao": "靠考烤", "ke": "可科客课克", "ken": "肯啃", "keng": "坑",
        "kong": "空控恐", "kou": "口扣", "ku": "哭苦库裤", "kua": "夸跨", "kuai": "快块",
        "kuan": "宽款", "kuang": "狂框", "kui": "亏愧", "kun": "困昆", "kuo": "扩括", "la": "拉啦辣",
        "lai": "来赖", "lan": "蓝懒烂拦", "lang": "浪狼朗", "lao": "老劳捞", "le": "了乐勒",
        "lei": "累类泪雷", "leng": "冷愣", "li": "里力立李礼离历", "lian": "连脸练联恋",
        "liang": "两亮量凉粮", "liao": "聊了料", "lie": "列烈", "lin": "林临邻", "ling": "零灵领令另",
        "liu": "六留流刘", "long": "龙隆笼", "lou": "楼漏露", "lu": "路录露陆鹿", "luan": "乱",
        "lun": "论轮", "luo": "落罗络", "ma": "吗妈马骂麻", "mai": "买卖麦埋", "man": "满慢忙漫",
        "mang": "忙盲", "mao": "猫毛冒帽", "me": "么", "mei": "没美每妹梅", "men": "们门闷",
        "meng": "梦猛蒙", "mi": "米迷密蜜", "mian": "面免棉", "miao": "秒妙苗喵", "mie": "灭",
        "min": "民敏", "ming": "明名命鸣", "miu": "谬", "mo": "摸莫默末磨", "mou": "某谋",
        "mu": "母目木幕", "na": "那拿哪纳", "nai": "奶耐乃", "nan": "男难南", "nang": "囊",
        "nao": "闹脑恼", "ne": "呢", "nei": "内", "nen": "嫩", "neng": "能", "ni": "你尼泥逆",
        "nian": "年念粘", "niang": "娘", "niao": "鸟尿", "nie": "捏", "nin": "您", "ning": "宁凝",
        "niu": "牛扭", "nong": "弄农浓", "nu": "怒努", "nuan": "暖", "nuo": "挪诺", "o": "哦噢",
        "ou": "偶欧呕", "pa": "怕爬趴啪", "pai": "拍排牌派", "pan": "盘盼判攀", "pang": "胖旁",
        "pao": "跑泡炮抛", "pei": "陪配赔", "pen": "喷盆", "peng": "碰朋鹏棚", "pi": "皮批披疲",
        "pian": "片骗偏", "piao": "票飘漂", "pie": "瞥", "pin": "品拼贫", "ping": "平评瓶屏",
        "po": "破婆泼", "pou": "剖", "pu": "普铺扑谱", "qi": "七起气期奇骑旗", "qia": "掐恰",
        "qian": "前钱千签欠浅", "qiang": "强抢墙枪", "qiao": "桥瞧敲巧", "qie": "切且",
        "qin": "亲琴勤寝", "qing": "请情清轻青晴", "qiong": "穷", "qiu": "秋求球丘", "qu": "去取区曲趣",
        "quan": "全权圈劝", "que": "却确缺雀", "qun": "群裙", "ran": "然燃染", "rang": "让嚷",
        "rao": "绕扰", "re": "热惹", "ren": "人认任忍仁", "reng": "仍扔", "ri": "日",
        "rong": "容荣融绒", "rou": "肉柔揉", "ru": "如入乳", "ruan": "软", "rui": "锐瑞",
        "run": "润", "ruo": "弱若", "sa": "撒洒", "sai": "赛塞腮", "san": "三散伞", "sang": "桑嗓",
        "sao": "扫骚嫂", "se": "色涩", "sen": "森", "sha": "沙杀傻啥", "shai": "晒筛",
        "shan": "山闪善扇删", "shang": "上商伤赏", "shao": "少烧稍绍", "she": "蛇舌射舍设",
        "shei": "谁", "shen": "深神身伸审", "sheng": "生声胜省剩升", "shi": "是时事十试师诗湿",
        "shou": "手受收首守瘦", "shu": "书数输树熟属鼠", "shua": "刷耍", "shuai": "帅甩衰",
        "shuan": "拴涮", "shuang": "双爽霜", "shui": "水睡谁税", "shun": "顺瞬", "shuo": "说硕",
        "si": "四思死司私丝", "song": "送松宋颂", "sou": "搜艘", "su": "速诉素宿苏", "suan": "算酸",
        "sui": "岁随碎虽", "sun": "孙损笋", "suo": "所锁缩索", "ta": "他她它塔踏", "tai": "太台抬态",
        "tan": "谈探摊贪炭", "tang": "糖躺汤烫堂", "tao": "套逃桃讨淘", "te": "特", "teng": "疼腾藤",
        "ti": "题提踢体替", "tian": "天甜填添", "tiao": "条跳调挑", "tie": "铁贴帖", "ting": "听停庭挺",
        "tong": "同通痛统童桶", "tou": "头投偷透", "tu": "图土吐兔涂", "tuan": "团", "tui": "推退腿",
        "tun": "吞屯", "tuo": "拖托脱驼", "wa": "哇挖娃袜", "wai": "外歪", "wan": "万晚完玩碗弯",
        "wang": "王网往忘望旺", "wei": "为位未味围喂微", "wen": "问文闻稳温吻", "weng": "翁嗡",
        "wo": "我窝握卧", "wu": "五无物屋舞误午", "xi": "西喜洗系细稀吸", "xia": "下夏虾吓瞎",
        "xian": "先现线闲鲜险县", "xiang": "想向香响项像箱", "xiao": "小笑校消晓效",
        "xie": "写谢鞋些斜歇", "xin": "新心信辛欣", "xing": "行星兴姓醒形", "xiong": "熊凶胸雄",
        "xiu": "修秀休羞绣", "xu": "需许续虚序", "xuan": "选宣旋悬", "xue": "学雪血靴穴",
        "xun": "寻训讯询熏", "ya": "呀牙压鸭雅", "yan": "眼言烟严盐演厌", "yang": "样养阳洋羊痒",
        "yao": "要药摇咬腰邀", "ye": "也夜业叶爷野", "yi": "一以已意医衣易亿", "yin": "音因银引印阴",
        "ying": "应英影硬赢迎", "yo": "哟", "yong": "用勇永拥泳", "you": "有又友油游右幼",
        "yu": "于与鱼雨语育玉遇", "yuan": "远原愿员圆源", "yue": "月越约阅悦", "yun": "云运晕匀",
        "za": "杂砸咋", "zai": "在再载仔", "zan": "赞咱攒", "zang": "脏葬", "zao": "早造遭澡躁",
        "ze": "则择责", "zei": "贼", "zen": "怎", "zeng": "增赠", "zha": "炸扎渣闸", "zhai": "摘宅窄债",
        "zhan": "站占战展斩粘", "zhang": "张长章涨帐仗", "zhao": "找照招朝罩", "zhe": "这着折哲",
        "zhen": "真针镇振珍震", "zheng": "正争整证挣睁", "zhi": "只知直指纸值至志",
        "zhong": "中种重终钟肿", "zhou": "周州粥皱宙", "zhu": "主住注猪竹祝煮", "zhua": "抓爪",
        "zhuai": "拽", "zhuan": "转专砖赚", "zhuang": "装撞壮庄", "zhui": "追坠锥", "zhun": "准",
        "zhuo": "桌捉着卓", "zi": "子自字资紫仔", "zong": "总综宗粽", "zou": "走奏揍", "zu": "组足租族祖",
        "zuan": "钻赚", "zui": "最嘴醉罪", "zun": "尊遵", "zuo": "做作左坐座昨",
        "nihao": "你好", "xiexie": "谢谢", "zaoshang": "早上", "wanshang": "晚上", "mingtian": "明天",
        "jintian": "今天", "zuotian": "昨天", "xianzai": "现在", "shenme": "什么", "weishenme": "为什么",
        "zenme": "怎么", "keyi": "可以", "zhidao": "知道", "xihuan": "喜欢", "pengyou": "朋友",
        "laoban": "老板", "gongzuo": "工作", "youxi": "游戏", "kehu": "客户", "xiaohongshu": "小红书",
        "douyin": "抖音", "weixin": "微信", "xiaoyu": "小鱼", "xiaomao": "小猫", "kexi": "可惜",
        "meiyou": "没有", "haode": "好的", "meishi": "没事", "fangxin": "放心", "jiayou": "加油",
        "xinlu": "辛苦", "xinku": "辛苦", "wanan": "晚安", "zaoan": "早安", "chifan": "吃饭",
        "shuijiao": "睡觉", "huijia": "回家", "shangban": "上班", "xiaban": "下班", "xiuxi": "休息"
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.92, green: 0.93, blue: 0.96, alpha: 1)

        cat.translatesAutoresizingMaskIntoConstraints = false
        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        candidateBar.showsHorizontalScrollIndicator = false
        keysStack.axis = .vertical
        keysStack.spacing = 8
        keysStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cat); view.addSubview(candidateBar); view.addSubview(keysStack)

        NSLayoutConstraint.activate([
            cat.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            cat.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
            cat.widthAnchor.constraint(equalToConstant: 104),
            cat.heightAnchor.constraint(equalToConstant: 96),
            candidateBar.leadingAnchor.constraint(equalTo: cat.trailingAnchor, constant: 4),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            candidateBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            candidateBar.heightAnchor.constraint(equalToConstant: 84),
            keysStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            keysStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            keysStack.topAnchor.constraint(equalTo: cat.bottomAnchor, constant: 4),
            keysStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6)
        ])
        let height = NSLayoutConstraint(item: view!, attribute: .height, relatedBy: .equal,
                                        toItem: nil, attribute: .notAnAttribute, multiplier: 1, constant: 348)
        height.priority = .defaultHigh
        view.addConstraint(height)

        let skinButton = UIButton(type: .system)
        skinButton.setTitle("换猫", for: .normal)
        skinButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        skinButton.setTitleColor(.secondaryLabel, for: .normal)
        skinButton.backgroundColor = UIColor.white.withAlphaComponent(0.85)
        skinButton.layer.cornerRadius = 12
        skinButton.translatesAutoresizingMaskIntoConstraints = false
        skinButton.addAction(UIAction { [weak self] _ in self?.cycleSkin() }, for: .touchUpInside)
        view.addSubview(skinButton)
        NSLayoutConstraint.activate([
            skinButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            skinButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            skinButton.widthAnchor.constraint(equalToConstant: 52),
            skinButton.heightAnchor.constraint(equalToConstant: 26)
        ])

        rebuildKeys()
        refreshCandidates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        cat.skin = CatStore.skin
    }

    private func cycleSkin() {
        let next = CatSkin(rawValue: (cat.skin.rawValue + 1) % CatSkin.allCases.count) ?? .black
        cat.skin = next
        CatStore.skin = next
        cat.keyTapped()
    }

    // MARK: - 候选栏
    private func refreshCandidates() {
        candidateBar.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 0
        func addButton(_ title: String, bold: Bool, action: @escaping () -> Void) {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: bold ? 19 : 17, weight: bold ? .semibold : .regular)
            b.setTitleColor(.label, for: .normal)
            b.backgroundColor = .white
            b.layer.cornerRadius = 10
            let font = b.titleLabel?.font ?? .systemFont(ofSize: 17)
            let w = max(44, title.size(withAttributes: [.font: font]).width + 22)
            b.frame = CGRect(x: x, y: 24, width: w, height: 40)
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            candidateBar.addSubview(b)
            x += w + 8
        }
        if chinese && !pinyin.isEmpty {
            let label = UILabel(frame: CGRect(x: 2, y: 0, width: 200, height: 20))
            label.text = pinyin
            label.font = .systemFont(ofSize: 15, weight: .medium)
            label.textColor = .secondaryLabel
            candidateBar.addSubview(label)
            if let chars = Self.dict[pinyin] {
                for (i, ch) in chars.enumerated() {
                    addButton(String(ch), bold: i == 0) { [weak self] in self?.commit(String(ch)) }
                }
            }
            // 前缀匹配的整词
            for (py, word) in Self.dict where py.hasPrefix(pinyin) && py != pinyin && word.count > 1 {
                addButton(word, bold: false) { [weak self] in self?.commit(word) }
            }
            addButton(pinyin, bold: false) { [weak self] in self?.commit(self?.pinyin ?? "") }
        } else {
            let tip = UILabel(frame: CGRect(x: 2, y: 26, width: 320, height: 36))
            tip.text = chinese ? "打拼音选字，小猫陪你敲" : "English mode，点中切回拼音"
            tip.font = .systemFont(ofSize: 15)
            tip.textColor = .secondaryLabel
            candidateBar.addSubview(tip)
        }
        candidateBar.contentSize = CGSize(width: max(x, candidateBar.bounds.width), height: 84)
        candidateBar.contentOffset = .zero
    }

    private func commit(_ text: String) {
        guard !text.isEmpty else { return }
        textDocumentProxy.insertText(text)
        pinyin = ""
        cat.keyTapped()
        refreshCandidates()
    }

    // MARK: - 键盘布局
    private func rebuildKeys() {
        keysStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch mode {
        case .letters:
            addRow(Array("qwertyuiop").map(String.init))
            addRow(Array("asdfghjkl").map(String.init), sidePad: 18)
            addRow(["⇧"] + Array("zxcvbnm").map(String.init) + ["⌫"])
        case .numbers:
            addRow(Array("1234567890").map(String.init))
            addRow(["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""])
            addRow(["#+= "] + [".", ",", "?", "!", "'", "。", "，", "？"] + ["⌫"])
        }
        addRow([mode == .letters ? "123" : "ABC", "🌐", chinese ? "中" : "EN", "空格", "换行"],
               weights: [1.2, 0.9, 0.9, 3.4, 1.4])
    }

    private func addRow(_ titles: [String], sidePad: CGFloat = 0, weights: [CGFloat]? = nil) {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fill
        if sidePad > 0 {
            let l = UIView(); l.widthAnchor.constraint(equalToConstant: sidePad).isActive = true
            row.addArrangedSubview(l)
        }
        for (i, title) in titles.enumerated() {
            let display = (mode == .letters && shifted && title.count == 1 && (title.first?.isLetter ?? false))
                ? title.uppercased() : title
            let b = UIButton(type: .system)
            b.setTitle(display, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: title.count > 1 ? 16 : 21)
            b.setTitleColor(.label, for: .normal)
            let special = ["⇧", "⌫", "123", "ABC", "🌐", "中", "EN", "换行", "#+= "].contains(title)
            b.backgroundColor = special ? UIColor(red: 0.78, green: 0.80, blue: 0.85, alpha: 1) : .white
            b.layer.cornerRadius = 8
            b.layer.shadowColor = UIColor.black.cgColor
            b.layer.shadowOpacity = 0.18
            b.layer.shadowOffset = CGSize(width: 0, height: 1)
            b.layer.shadowRadius = 0
            b.heightAnchor.constraint(equalToConstant: 50).isActive = true
            if let weights, i < weights.count, i > 0 {
                b.widthAnchor.constraint(equalTo: row.arrangedSubviews[0].widthAnchor,
                                         multiplier: weights[i] / weights[0]).isActive = true
            } else if weights == nil {
                // 等宽由 stack fill 处理
            }
            b.addAction(UIAction { [weak self] _ in self?.keyPressed(title) }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        if sidePad > 0 {
            let r = UIView(); r.widthAnchor.constraint(equalToConstant: sidePad).isActive = true
            row.addArrangedSubview(r)
        }
        keysStack.addArrangedSubview(row)
    }

    private func keyPressed(_ title: String) {
        cat.keyTapped()
        switch title {
        case "⇧":
            shifted.toggle(); rebuildKeys()
        case "⌫":
            if chinese && !pinyin.isEmpty { pinyin.removeLast(); refreshCandidates() }
            else { textDocumentProxy.deleteBackward() }
        case "123":
            mode = .numbers; rebuildKeys()
        case "ABC":
            mode = .letters; rebuildKeys()
        case "#+= ":
            mode = .letters; rebuildKeys()
        case "🌐":
            if !pinyin.isEmpty { commit(pinyin) }
            advanceToNextInputMode()
        case "中", "EN":
            if !pinyin.isEmpty { commit(pinyin) }
            chinese.toggle(); rebuildKeys(); refreshCandidates()
        case "空格":
            if chinese && !pinyin.isEmpty {
                if let first = Self.dict[pinyin]?.first { commit(String(first)) }
                else { commit(pinyin) }
            } else {
                textDocumentProxy.insertText(" ")
            }
        case "换行":
            if !pinyin.isEmpty { commit(pinyin) }
            textDocumentProxy.insertText("\n")
        default:
            if chinese && mode == .letters && title.count == 1 && (title.first?.isLetter ?? false) {
                pinyin += title.lowercased()
                refreshCandidates()
            } else {
                let out = shifted ? title.uppercased() : title
                textDocumentProxy.insertText(out)
                if shifted { shifted = false; rebuildKeys() }
            }
        }
    }
}
