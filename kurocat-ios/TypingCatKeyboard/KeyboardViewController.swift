import UIKit

/// 打字小猫键盘 v1.1：外观和打字体验按 iOS 系统拼音 26 键全键盘靠。
/// 小猫趴在候选栏左侧，打字时双爪跟着敲。中文是内置拼音词库（单字+常用词+简拼+分词组句），
/// 不是系统输入法：没有云联想、没有整句智能纠错，只有本机选词频次学习（选过的候选下次靠前）。
@objc(KeyboardViewController)
final class KeyboardViewController: UIInputViewController {
    private let cat = CatView()
    private let candidateBar = UIScrollView()
    private let keysStack = UIStackView()
    private let bubble = UILabel()
    private var expandedView: UIView?
    private var mode: Mode = .letters
    private var shifted = false
    private var capsLock = false
    private var lastShiftTap: TimeInterval = 0
    private var chinese = true
    private var pinyin = ""
    private var deleteTimer: Timer?
    private var deleteDelay: Timer?

    private enum Mode { case letters, numbers, symbols }

    // MARK: - 词库（懒加载，紧凑存储；约 700 条，键盘扩展内存无压力）
    // 单字表：拼音 -> 候选字（常用在前）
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

    // 常用词表：分音节拼音 -> 词（自动生成全拼和简拼索引，如 ni hao -> nihao / nh）
    private static let words: [(String, String)] = [
        ("ni hao", "你好"), ("xie xie", "谢谢"), ("zai jian", "再见"), ("dui bu qi", "对不起"),
        ("mei guan xi", "没关系"), ("bu ke qi", "不客气"), ("qing wen", "请问"), ("ma fan", "麻烦"),
        ("jin tian", "今天"), ("ming tian", "明天"), ("zuo tian", "昨天"), ("xian zai", "现在"),
        ("zao shang", "早上"), ("wan shang", "晚上"), ("zhong wu", "中午"), ("xia wu", "下午"),
        ("shang wu", "上午"), ("wan an", "晚安"), ("zao an", "早安"), ("shen me", "什么"),
        ("wei shen me", "为什么"), ("zen me", "怎么"), ("zen me yang", "怎么样"), ("ke yi", "可以"),
        ("zhi dao", "知道"), ("xi huan", "喜欢"), ("peng you", "朋友"), ("lao ban", "老板"),
        ("gong zuo", "工作"), ("you xi", "游戏"), ("ke hu", "客户"), ("xiao hong shu", "小红书"),
        ("dou yin", "抖音"), ("wei xin", "微信"), ("xiao mao", "小猫"), ("mei you", "没有"),
        ("hao de", "好的"), ("mei shi", "没事"), ("fang xin", "放心"), ("jia you", "加油"),
        ("xin ku", "辛苦"), ("chi fan", "吃饭"), ("shui jiao", "睡觉"), ("hui jia", "回家"),
        ("shang ban", "上班"), ("xia ban", "下班"), ("xiu xi", "休息"), ("shou ji", "手机"),
        ("dian nao", "电脑"), ("wang luo", "网络"), ("shi pin", "视频"), ("zhi bo", "直播"),
        ("zhu bo", "主播"), ("fen si", "粉丝"), ("guan zhu", "关注"), ("xia zai", "下载"),
        ("an zhuang", "安装"), ("zhang hao", "账号"), ("mi ma", "密码"), ("deng lu", "登录"),
        ("zhu ce", "注册"), ("chong zhi", "充值"), ("fu kuan", "付款"), ("zhuan zhang", "转账"),
        ("hong bao", "红包"), ("you hui", "优惠"), ("mian fei", "免费"), ("huo dong", "活动"),
        ("fu li", "福利"), ("jiang li", "奖励"), ("ren wu", "任务"), ("deng ji", "等级"),
        ("zhuang bei", "装备"), ("fu ben", "副本"), ("gong hui", "公会"), ("zhan li", "战力"),
        ("xin shou", "新手"), ("lao shou", "老手"), ("da lao", "大佬"), ("xiao di", "小弟"),
        ("lao da", "老大"), ("xiong di", "兄弟"), ("jie mei", "姐妹"), ("jia ren", "家人"),
        ("fu mu", "父母"), ("hai zi", "孩子"), ("xue sheng", "学生"), ("lao shi", "老师"),
        ("tong shi", "同事"), ("ling dao", "领导"), ("yuan gong", "员工"), ("tuan dui", "团队"),
        ("hui yi", "会议"), ("bao gao", "汇报"), ("shu ju", "数据"), ("mu biao", "目标"),
        ("ji hua", "计划"), ("an pai", "安排"), ("wen ti", "问题"), ("jie jue", "解决"),
        ("fang fa", "方法"), ("xiao guo", "效果"), ("cheng ji", "成绩"), ("jin bu", "进步"),
        ("nu li", "努力"), ("jian chi", "坚持"), ("cheng gong", "成功"), ("shi bai", "失败"),
        ("ji hui", "机会"), ("tiao zhan", "挑战"), ("ya li", "压力"), ("xin tai", "心态"),
        ("qing xu", "情绪"), ("kai xin", "开心"), ("nan guo", "难过"), ("sheng qi", "生气"),
        ("gao xing", "高兴"), ("xing fu", "幸福"), ("kuai le", "快乐"), ("jian kang", "健康"),
        ("ping an", "平安"), ("shun li", "顺利"), ("an quan", "安全"), ("wei xian", "危险"),
        ("zhong yao", "重要"), ("te bie", "特别"), ("fei chang", "非常"), ("hen duo", "很多"),
        ("suo you", "所有"), ("mei ge", "每个"), ("zhe ge", "这个"), ("na ge", "那个"),
        ("zhe li", "这里"), ("na li", "那里"), ("shen me shi hou", "什么时候"), ("duo shao", "多少"),
        ("ji ge", "几个"), ("yi xie", "一些"), ("yi dian", "一点"), ("yi xia", "一下"),
        ("yi qi", "一起"), ("yi zhi", "一直"), ("yi jing", "已经"), ("hai shi", "还是"),
        ("huo zhe", "或者"), ("dan shi", "但是"), ("yin wei", "因为"), ("suo yi", "所以"),
        ("ru guo", "如果"), ("sui ran", "虽然"), ("er qie", "而且"), ("ran hou", "然后"),
        ("xian zai jiu", "现在就"), ("ma shang", "马上"), ("li ke", "立刻"), ("jin kuai", "尽快"),
        ("man man", "慢慢"), ("kuai dian", "快点"), ("deng yi xia", "等一下"), ("kan yi xia", "看一下"),
        ("shuo yi xia", "说一下"), ("wen yi xia", "问一下"), ("shi yi xia", "试一下"), ("xiang yi xia", "想一下"),
        ("wo men", "我们"), ("ni men", "你们"), ("ta men", "他们"), ("da jia", "大家"),
        ("zi ji", "自己"), ("bie ren", "别人"), ("you ren", "有人"), ("mei ren", "没人"),
        ("wo ai ni", "我爱你"), ("xiang ni", "想你"), ("ai ni", "爱你"), ("bao bao", "宝宝"),
        ("qin ai de", "亲爱的"), ("xiao jie jie", "小姐姐"), ("xiao ge ge", "小哥哥"), ("shuai ge", "帅哥"),
        ("mei nv", "美女"), ("ke ai", "可爱"), ("piao liang", "漂亮"), ("hao kan", "好看"),
        ("hao ting", "好听"), ("hao chi", "好吃"), ("hao wan", "好玩"), ("you qu", "有趣"),
        ("wu liao", "无聊"), ("lei si", "累死"), ("e si", "饿死"), ("re si", "热死"),
        ("leng si", "冷死"), ("xiao si", "笑死"), ("qi si", "气死"), ("fan si", "烦死"),
        ("zhen de", "真的"), ("jia de", "假的"), ("ke neng", "可能"), ("ying gai", "应该"),
        ("bi xu", "必须"), ("yi ding", "一定"), ("ken ding", "肯定"), ("gu ji", "估计"),
        ("da gai", "大概"), ("cha bu duo", "差不多"), ("ji ben", "基本"), ("wan quan", "完全"),
        ("jue dui", "绝对"), ("te bie hao", "特别好"), ("tai hao le", "太好了"), ("tai bang le", "太棒了"),
        ("bu cuo", "不错"), ("hen hao", "很好"), ("hen bang", "很棒"), ("li hai", "厉害"),
        ("niu bi", "牛逼"), ("pei fu", "佩服"), ("gan xie", "感谢"), ("duo xie", "多谢"),
        ("bu yong xie", "不用谢"), ("bu hao yi si", "不好意思"), ("bao qian", "抱歉"), ("yuan liang", "原谅"),
        ("sheng ri kuai le", "生日快乐"), ("xin nian kuai le", "新年快乐"), ("gong xi fa cai", "恭喜发财"),
        ("wan shi ru yi", "万事如意"), ("xin xiang shi cheng", "心想事成"), ("yi fan feng shun", "一帆风顺"),
        ("sheng yi xing long", "生意兴隆"), ("cai yuan gun gun", "财源滚滚"), ("hong hong huo huo", "红红火火"),
        ("ping ping an an", "平平安安"), ("jian jian kang kang", "健健康康"), ("kai kai xin xin", "开开心心"),
        ("shun shun li li", "顺顺利利"), ("mei mei man man", "美美满满"), ("tuan tuan yuan yuan", "团团圆圆"),
        ("xian xia", "仙侠"), ("xiu xian", "修仙"), ("jiang hu", "江湖"), ("wu lin", "武林"),
        ("men pai", "门派"), ("zhang men", "掌门"), ("shi fu", "师父"), ("tu di", "徒弟"),
        ("fa bao", "法宝"), ("ling shi", "灵石"), ("dan yao", "丹药"), ("jing jie", "境界"),
        ("tu po", "突破"), ("fei sheng", "飞升"), ("du jie", "渡劫"), ("ling gen", "灵根"),
        ("xiu lian", "修炼"), ("gong fa", "功法"), ("jian fa", "剑法"), ("dao fa", "刀法"),
        ("qing gong", "轻功"), ("nei li", "内力"), ("zhen qi", "真气"), ("ling qi", "灵气"),
        ("tian xia", "天下"), ("wu shuang", "无双"), ("ba zhu", "霸主"), ("wang zhe", "王者"),
        ("ying xiong", "英雄"), ("hao jie", "豪杰"), ("gao shou", "高手"), ("da xia", "大侠"),
        ("shao xia", "少侠"), ("nv xia", "女侠"), ("jiang hu ren", "江湖人"), ("wu lin meng zhu", "武林盟主")
    ]

    private static var fullIndex: [String: [String]] = {
        var m: [String: [String]] = [:]
        for (py, w) in words { m[py.replacingOccurrences(of: " ", with: ""), default: []].append(w) }
        return m
    }()
    private static var initialIndex: [String: [String]] = {
        var m: [String: [String]] = [:]
        for (py, w) in words {
            let ini = py.split(separator: " ").compactMap { $0.first }.map(String.init).joined()
            if ini.count > 1 { m[ini, default: []].append(w) }
        }
        return m
    }()

    // 选词频次学习（本机 standard defaults，上限 200 条）
    private var usage: [String: Int] {
        get { (UserDefaults.standard.dictionary(forKey: "cat.usage") as? [String: Int]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "cat.usage") }
    }

    // MARK: - 外观（接近系统键盘，深浅色跟随）
    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }
    private var bgColor: UIColor { dark ? UIColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1)
                                         : UIColor(red: 0.82, green: 0.84, blue: 0.87, alpha: 1) }
    private var keyColor: UIColor { dark ? UIColor(red: 0.35, green: 0.35, blue: 0.37, alpha: 1) : .white }
    private var specialColor: UIColor { dark ? UIColor(red: 0.20, green: 0.20, blue: 0.22, alpha: 1)
                                              : UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1) }
    private var textColor: UIColor { dark ? .white : .black }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bgColor

        cat.translatesAutoresizingMaskIntoConstraints = false
        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        candidateBar.showsHorizontalScrollIndicator = false
        keysStack.axis = .vertical
        keysStack.spacing = 11
        keysStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cat); view.addSubview(candidateBar); view.addSubview(keysStack)

        NSLayoutConstraint.activate([
            cat.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 2),
            cat.topAnchor.constraint(equalTo: view.topAnchor, constant: 0),
            cat.widthAnchor.constraint(equalToConstant: 82),
            cat.heightAnchor.constraint(equalToConstant: 88),
            candidateBar.leadingAnchor.constraint(equalTo: cat.trailingAnchor, constant: 2),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            candidateBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
            candidateBar.heightAnchor.constraint(equalToConstant: 86),
            keysStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3),
            keysStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
            keysStack.topAnchor.constraint(equalTo: cat.bottomAnchor, constant: 4),
            keysStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6)
        ])
        let height = NSLayoutConstraint(item: view!, attribute: .height, relatedBy: .equal,
                                        toItem: nil, attribute: .notAnAttribute, multiplier: 1, constant: 356)
        height.priority = .defaultHigh
        view.addConstraint(height)

        bubble.isHidden = true
        bubble.textAlignment = .center
        bubble.font = .systemFont(ofSize: 30)
        bubble.backgroundColor = keyColor
        bubble.textColor = textColor
        bubble.layer.cornerRadius = 10
        bubble.layer.shadowColor = UIColor.black.cgColor
        bubble.layer.shadowOpacity = 0.25
        bubble.layer.shadowOffset = CGSize(width: 0, height: 1)
        bubble.layer.shadowRadius = 3
        view.addSubview(bubble)

        let skinButton = UIButton(type: .system)
        skinButton.setTitle("换猫", for: .normal)
        skinButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        skinButton.setTitleColor(.secondaryLabel, for: .normal)
        skinButton.backgroundColor = keyColor.withAlphaComponent(0.85)
        skinButton.layer.cornerRadius = 11
        skinButton.translatesAutoresizingMaskIntoConstraints = false
        skinButton.addAction(UIAction { [weak self] _ in self?.cycleSkin() }, for: .touchUpInside)
        view.addSubview(skinButton)
        NSLayoutConstraint.activate([
            skinButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            skinButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            skinButton.widthAnchor.constraint(equalToConstant: 50),
            skinButton.heightAnchor.constraint(equalToConstant: 24)
        ])

        rebuildKeys()
        refreshCandidates()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        view.backgroundColor = bgColor
        cat.skin = CatStore.skin
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        view.backgroundColor = bgColor
        rebuildKeys(); refreshCandidates()
    }

    private func cycleSkin() {
        let next = CatSkin(rawValue: (cat.skin.rawValue + 1) % CatSkin.allCases.count) ?? .black
        cat.skin = next
        CatStore.skin = next
        cat.keyTapped()
    }

    // MARK: - 候选生成
    private func candidates(for py: String) -> [String] {
        guard !py.isEmpty else { return [] }
        var out: [String] = []
        func push(_ s: String) { if !s.isEmpty && !out.contains(s) { out.append(s) } }
        // 1 整词全拼精确
        (Self.fullIndex[py] ?? []).forEach(push)
        // 2 单字精确（按选词频次排序）
        if let chars = Self.dict[py] {
            let sorted = chars.map(String.init).sorted {
                (usage["\(py)|\($0)"] ?? 0) > (usage["\(py)|\($1)"] ?? 0)
            }
            sorted.forEach(push)
        }
        // 3 简拼精确
        (Self.initialIndex[py] ?? []).forEach(push)
        // 4 分词组句：woaini -> 我爱你
        if py.count >= 4, let composed = compose(py) { push(composed) }
        // 5 全拼前缀整词
        if py.count >= 2 {
            for (full, ws) in Self.fullIndex where full.hasPrefix(py) && full != py {
                ws.forEach(push)
                if out.count >= 40 { break }
            }
        }
        return Array(out.prefix(40))
    }

    private func compose(_ py: String) -> String? {
        // DP 切分音节，优先音节少、单音节长
        let n = py.count
        let chars = Array(py)
        var best: [Int: [String]] = [0: []]
        for i in 0..<n {
            guard let cur = best[i] else { continue }
            for len in stride(from: min(6, n - i), through: 1, by: -1) {
                let syl = String(chars[i..<(i + len)])
                guard Self.dict[syl] != nil else { continue }
                let next = cur + [syl]
                if best[i + len] == nil || next.count < best[i + len]!.count {
                    best[i + len] = next
                }
            }
        }
        guard let syls = best[n], syls.count >= 2 else { return nil }
        var result = ""
        for syl in syls {
            guard let first = Self.dict[syl]?.first else { return nil }
            result.append(first)
        }
        return result
    }

    // MARK: - 候选栏
    private func refreshCandidates() {
        candidateBar.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 0
        func addButton(_ title: String, bold: Bool, action: @escaping () -> Void) {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: bold ? 21 : 20, weight: bold ? .semibold : .regular)
            b.setTitleColor(textColor, for: .normal)
            let font = b.titleLabel?.font ?? .systemFont(ofSize: 20)
            let w = max(46, title.size(withAttributes: [.font: font]).width + 24)
            b.frame = CGRect(x: x, y: 34, width: w, height: 44)
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            candidateBar.addSubview(b)
            x += w + 2
        }
        if chinese && !pinyin.isEmpty {
            let label = UILabel(frame: CGRect(x: 4, y: 4, width: 260, height: 24))
            label.text = pinyin
            label.font = .systemFont(ofSize: 17, weight: .medium)
            label.textColor = .secondaryLabel
            candidateBar.addSubview(label)
            let cands = candidates(for: pinyin)
            for (i, c) in cands.enumerated() {
                addButton(c, bold: i == 0) { [weak self] in self?.commit(c) }
            }
            if cands.count > 5 {
                addButton("⌄", bold: false) { [weak self] in self?.toggleExpanded(cands) }
            }
            addButton(pinyin, bold: false) { [weak self] in self?.commit(self?.pinyin ?? "", raw: true) }
        } else {
            let tip = UILabel(frame: CGRect(x: 6, y: 30, width: 300, height: 36))
            tip.text = chinese ? "打拼音选字，小猫陪你敲" : "English，点中/英切回拼音"
            tip.font = .systemFont(ofSize: 15)
            tip.textColor = .secondaryLabel
            candidateBar.addSubview(tip)
        }
        candidateBar.contentSize = CGSize(width: max(x, candidateBar.bounds.width), height: 86)
        candidateBar.contentOffset = .zero
    }

    private func toggleExpanded(_ cands: [String]) {
        if let ev = expandedView { ev.removeFromSuperview(); expandedView = nil; return }
        let ev = UIView(frame: keysStack.frame)
        ev.backgroundColor = bgColor
        ev.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let scroll = UIScrollView(frame: ev.bounds)
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ev.addSubview(scroll)
        var x: CGFloat = 8, y: CGFloat = 8
        let maxX = max(ev.bounds.width, 320) - 8
        for (i, c) in cands.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(c, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 20, weight: i == 0 ? .semibold : .regular)
            b.setTitleColor(textColor, for: .normal)
            b.backgroundColor = keyColor
            b.layer.cornerRadius = 8
            let font = b.titleLabel?.font ?? .systemFont(ofSize: 20)
            let w = max(52, c.size(withAttributes: [.font: font]).width + 28)
            if x + w > maxX { x = 8; y += 52 }
            b.frame = CGRect(x: x, y: y, width: w, height: 44)
            b.addAction(UIAction { [weak self] _ in
                self?.expandedView?.removeFromSuperview(); self?.expandedView = nil
                self?.commit(c)
            }, for: .touchUpInside)
            scroll.addSubview(b)
            x += w + 8
        }
        scroll.contentSize = CGSize(width: maxX, height: y + 56)
        view.addSubview(ev)
        expandedView = ev
    }

    private func syncMarked() {
        if chinese && !pinyin.isEmpty {
            textDocumentProxy.setMarkedText(pinyin, selectedRange: NSRange(location: pinyin.count, length: 0))
        } else {
            textDocumentProxy.unmarkText()
        }
    }

    private func commit(_ text: String, raw: Bool = false) {
        guard !text.isEmpty else { return }
        if !raw && chinese && !pinyin.isEmpty {
            var u = usage
            u["\(pinyin)|\(text)", default: 0] += 1
            if u.count > 200 {
                u = Dictionary(uniqueKeysWithValues: u.sorted { $0.value > $1.value }.prefix(150).map { ($0.key, $0.value) })
            }
            usage = u
        }
        pinyin = ""
        textDocumentProxy.setMarkedText(text, selectedRange: NSRange(location: text.count, length: 0))
        textDocumentProxy.unmarkText()
        cat.keyTapped()
        refreshCandidates()
    }

    // MARK: - 键盘布局（系统拼音 26 键位置）
    private func rebuildKeys() {
        keysStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch mode {
        case .letters:
            addRow(Array("qwertyuiop").map(String.init))
            addRow(Array("asdfghjkl").map(String.init), sidePad: 19)
            addRow(["⇧"] + Array("zxcvbnm").map(String.init) + ["⌫"],
                   weights: [1.45] + Array(repeating: 1.0, count: 7) + [1.45])
        case .numbers:
            addRow(Array("1234567890").map(String.init))
            addRow(["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""])
            addRow(["#+="] + [".", ",", "?", "!", "'", "。", "，", "？"] + ["⌫"],
                   weights: [1.45] + Array(repeating: 1.0, count: 8) + [1.45])
        case .symbols:
            addRow(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="])
            addRow(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"])
            addRow(["123"] + [".", ",", "?", "!", "'", "。", "，", "？"] + ["⌫"],
                   weights: [1.45] + Array(repeating: 1.0, count: 8) + [1.45])
        }
        var bottom: [String] = [mode == .letters ? "123" : "ABC"]
        var weights: [CGFloat] = [1.25]
        if needsInputModeSwitchKey { bottom.append("🌐"); weights.append(0.95) }
        bottom += ["中/英", "空格", "换行"]
        weights += [1.05, 3.6, 1.5]
        addRow(bottom, weights: weights)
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
            let display: String
            if title == "⇧" { display = capsLock ? "⇪" : "⇧" }
            else if mode == .letters && (shifted || capsLock) && title.count == 1 && (title.first?.isLetter ?? false) {
                display = title.uppercased()
            } else { display = title }
            let b = UIButton(type: .custom)
            b.accessibilityIdentifier = title
            b.setTitle(display, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: title.count > 1 ? 16 : 22)
            b.setTitleColor(textColor, for: .normal)
            let special = ["⇧", "⌫", "123", "ABC", "#+=", "🌐", "中/英", "换行"].contains(title)
            b.backgroundColor = special ? specialColor : keyColor
            if title == "⇧" && (shifted || capsLock) { b.backgroundColor = keyColor }
            b.layer.cornerRadius = 5
            b.layer.shadowColor = UIColor.black.cgColor
            b.layer.shadowOpacity = dark ? 0.4 : 0.35
            b.layer.shadowOffset = CGSize(width: 0, height: 1)
            b.layer.shadowRadius = 0
            b.heightAnchor.constraint(equalToConstant: 54).isActive = true
            if let weights, i < weights.count, i > 0 {
                b.widthAnchor.constraint(equalTo: row.arrangedSubviews[sidePad > 0 ? 1 : 0].widthAnchor,
                                         multiplier: weights[i] / weights[0]).isActive = true
            }
            b.addTarget(self, action: #selector(keyDown(_:)), for: .touchDown)
            b.addTarget(self, action: #selector(keyUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            row.addArrangedSubview(b)
        }
        if sidePad > 0 {
            let r = UIView(); r.widthAnchor.constraint(equalToConstant: sidePad).isActive = true
            row.addArrangedSubview(r)
        }
        keysStack.addArrangedSubview(row)
    }

    @objc private func keyDown(_ sender: UIButton) {
        let title = sender.accessibilityIdentifier ?? ""
        // 按下放大气泡（单字符键，系统键盘同款）
        if title.count == 1 {
            let f = sender.convert(sender.bounds, to: view)
            bubble.text = sender.currentTitle
            bubble.frame = CGRect(x: max(2, min(f.minX - 9, view.bounds.width - f.width - 20)), y: f.minY - 60, width: f.width + 18, height: 58)
            bubble.isHidden = false
            view.bringSubviewToFront(bubble)
        }
        if title == "⌫" {
            keyPressed(title)
            deleteDelay?.invalidate()
            deleteDelay = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                self?.deleteTimer?.invalidate()
                self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
                    self?.keyPressed("⌫")
                }
            }
        } else {
            keyPressed(title)
        }
    }

    @objc private func keyUp(_ sender: UIButton) {
        bubble.isHidden = true
        deleteDelay?.invalidate(); deleteDelay = nil
        deleteTimer?.invalidate(); deleteTimer = nil
    }

    private func keyPressed(_ title: String) {
        cat.keyTapped()
        switch title {
        case "⇧":
            let now = CACurrentMediaTime()
            if now - lastShiftTap < 0.35 { capsLock.toggle(); shifted = false }
            else if capsLock { capsLock = false }
            else { shifted.toggle() }
            lastShiftTap = now
            rebuildKeys()
        case "⌫":
            if chinese && !pinyin.isEmpty {
                pinyin.removeLast()
                if pinyin.isEmpty { textDocumentProxy.unmarkText() } else { syncMarked() }
                refreshCandidates()
            } else {
                textDocumentProxy.deleteBackward()
            }
        case "123":
            mode = .numbers; rebuildKeys()
        case "ABC":
            mode = .letters; rebuildKeys()
        case "#+=":
            mode = .symbols; rebuildKeys()
        case "🌐":
            if !pinyin.isEmpty { commit(pinyin, raw: true) }
            advanceToNextInputMode()
        case "中/英":
            if !pinyin.isEmpty { commit(pinyin, raw: true) }
            chinese.toggle(); rebuildKeys(); refreshCandidates()
        case "空格":
            if chinese && !pinyin.isEmpty {
                if let first = candidates(for: pinyin).first { commit(first) }
                else { commit(pinyin, raw: true) }
            } else {
                textDocumentProxy.insertText(" ")
            }
        case "换行":
            if chinese && !pinyin.isEmpty { commit(pinyin, raw: true) }
            else { textDocumentProxy.insertText("\n") }
        default:
            if chinese && mode == .letters && title.count == 1 && (title.first?.isLetter ?? false) {
                pinyin += title.lowercased()
                syncMarked()
                refreshCandidates()
            } else {
                if chinese && !pinyin.isEmpty {
                    if let first = candidates(for: pinyin).first { commit(first) }
                    else { commit(pinyin, raw: true) }
                }
                let out = (shifted || capsLock) ? title.uppercased() : title
                textDocumentProxy.insertText(out)
                if shifted && !capsLock { shifted = false; rebuildKeys() }
            }
        }
    }
}
