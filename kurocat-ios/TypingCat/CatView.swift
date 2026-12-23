import UIKit

enum CatSkin: Int, CaseIterable {
    case black = 0, orange = 1, ragdoll = 2, photo = 3
    var name: String { ["小黑猫", "大橘猫", "布偶猫", "我家猫"][rawValue] }
    var body: UIColor {
        switch self {
        case .black: return UIColor(red: 0.16, green: 0.16, blue: 0.20, alpha: 1)
        case .orange: return UIColor(red: 0.96, green: 0.62, blue: 0.25, alpha: 1)
        case .ragdoll: return UIColor(red: 0.97, green: 0.93, blue: 0.86, alpha: 1)
        case .photo: return UIColor(red: 0.92, green: 0.78, blue: 0.58, alpha: 1)
        }
    }
    var belly: UIColor {
        switch self {
        case .black: return UIColor(red: 0.30, green: 0.30, blue: 0.36, alpha: 1)
        case .orange: return UIColor(red: 1.0, green: 0.85, blue: 0.62, alpha: 1)
        case .ragdoll, .photo: return UIColor.white
        }
    }
    var ear: UIColor {
        switch self {
        case .black: return UIColor(red: 0.16, green: 0.16, blue: 0.20, alpha: 1)
        case .orange: return UIColor(red: 0.96, green: 0.62, blue: 0.25, alpha: 1)
        case .ragdoll: return UIColor(red: 0.45, green: 0.32, blue: 0.24, alpha: 1)
        case .photo: return UIColor(red: 0.92, green: 0.78, blue: 0.58, alpha: 1)
        }
    }
    var eye: UIColor {
        switch self {
        case .black: return UIColor(red: 0.35, green: 0.95, blue: 0.45, alpha: 1)
        case .orange: return UIColor(red: 0.20, green: 0.55, blue: 0.25, alpha: 1)
        case .ragdoll: return UIColor(red: 0.25, green: 0.55, blue: 0.95, alpha: 1)
        case .photo: return UIColor(red: 0.25, green: 0.18, blue: 0.10, alpha: 1)
        }
    }
}

/// 皮肤只存各自的 standard defaults，不用 App Group：
/// 自签证书的描述文件里通常没有 App Group 权限，扩展带着这个授权会被系统在加载时直接杀掉。
/// 键盘里点「换猫」按钮换皮肤，App 里选的皮肤只影响 App 预览。
final class CatStore {
    static var skin: CatSkin {
        // v1.3 换新 key：默认就是老大家的奶油金长毛猫（照片抠图），旧版存的小黑猫不再覆盖默认
        get {
            guard UserDefaults.standard.object(forKey: "cat.skin.v2") != nil else { return .photo }
            return CatSkin(rawValue: UserDefaults.standard.integer(forKey: "cat.skin.v2")) ?? .photo
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "cat.skin.v2") }
    }
}

/// 代码绘制的打字小猫：打字双爪交替敲、尾巴摇；停打眨眼歪头呼吸；点它会眯眼生气。
final class CatView: UIView {
    var skin: CatSkin = .photo { didSet { updatePhoto(); setNeedsDisplay() } }
    private var blinkTimer: Timer?
    private var t: CGFloat = 0
    private var lastKeyAt: TimeInterval = 0
    private var pawSide: CGFloat = 1          // 1 右爪下，-1 左爪下
    private var pawAnim: CGFloat = 0          // 敲击动画进度
    private var reactionUntil: TimeInterval = 0
    private var blinkUntil: TimeInterval = 0
    private var nextBlink: TimeInterval = 2

    private let photoView = UIImageView()
    private static let photoImage: UIImage? = {
        guard let path = Bundle.main.path(forResource: "cat", ofType: "png") else { return nil }
        return UIImage(contentsOfFile: path)
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        photoView.contentMode = .scaleAspectFit
        photoView.isUserInteractionEnabled = false
        addSubview(photoView)
        updatePhoto()
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
        isUserInteractionEnabled = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updatePhoto() {
        let show = skin == .photo && Self.photoImage != nil
        photoView.image = show ? Self.photoImage : nil
        photoView.isHidden = !show
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        photoView.frame = bounds
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        blinkTimer?.invalidate(); blinkTimer = nil
        guard window != nil else { return }
        skin = CatStore.skin
        scheduleBlink()
    }

    // 待机不跑定时器全量重绘（旧版 20fps draw 是卡顿来源）：只用一次性定时器眨眼。
    private func scheduleBlink() {
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: Double.random(in: 2.4...4.5), repeats: false) { [weak self] _ in
            guard let self, self.window != nil else { return }
            self.blinkUntil = CACurrentMediaTime() + 0.16
            self.setNeedsDisplay()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.setNeedsDisplay(); self?.scheduleBlink()
            }
        }
    }

    func keyTapped() {
        lastKeyAt = CACurrentMediaTime()
        pawSide = -pawSide
        pawAnim = 1
        t += 0.35
        setNeedsDisplay()
        // 动作走 transform（GPU 合成，不重绘）：整猫上下颠 + 左右歪，打字必动、肉眼可见。
        // 旧版只靠 20fps 定时器改爪子位置，幅度太小，看起来像没动。
        layer.removeAllAnimations()
        transform = CGAffineTransform(translationX: 0, y: -3).rotated(by: pawSide * 0.05)
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 2,
                       options: [.allowUserInteraction]) { self.transform = .identity }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self else { return }
            if CACurrentMediaTime() - self.lastKeyAt >= 0.28 { self.pawAnim = 0; self.setNeedsDisplay() }
        }
    }

    @objc private func tapped() {
        reactionUntil = CACurrentMediaTime() + 1.2
        pawAnim = 1
        setNeedsDisplay()
        layer.removeAllAnimations()
        transform = CGAffineTransform(scaleX: 1.12, y: 0.9)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.4, initialSpringVelocity: 2,
                       options: [.allowUserInteraction]) { self.transform = .identity }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
            self?.pawAnim = 0; self?.setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        if skin == .photo && Self.photoImage != nil { return }  // 照片猫走 photoView，动画靠 transform
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let now = CACurrentMediaTime()
        let typing = now - lastKeyAt < 0.9
        let reacting = now < reactionUntil
        let blinking = now < blinkUntil || reacting
        let w = bounds.width, h = bounds.height
        let s = min(w, h) / 200.0
        let cx = w / 2
        let ground = h - 14 * s
        let breathe = typing ? 0 : sin(t * 2.2) * 2.5 * s
        let tilt: CGFloat = typing ? sin(t * 10) * 0.03 : (reacting ? 0.10 : sin(t * 0.9) * 0.06)

        ctx.saveGState()
        ctx.translateBy(x: cx, y: ground)
        ctx.scaleBy(x: s, y: s)

        // 尾巴
        let wag = typing ? pawSide * 18 : sin(t * 3.2) * 10
        ctx.setStrokeColor(skin.body.cgColor)
        ctx.setLineWidth(15); ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 52, y: -34))
        ctx.addQuadCurve(to: CGPoint(x: 92 + wag, y: -96), control: CGPoint(x: 96, y: -40))
        ctx.strokePath()
        ctx.setFillColor(skin.belly.cgColor)
        ctx.fillEllipse(in: CGRect(x: 82 + wag, y: -108, width: 22, height: 22))

        // 身体
        ctx.setFillColor(skin.body.cgColor)
        ctx.fillEllipse(in: CGRect(x: -58, y: -92 + breathe, width: 116, height: 92 - breathe))
        ctx.setFillColor(skin.belly.cgColor)
        ctx.fillEllipse(in: CGRect(x: -34, y: -66 + breathe, width: 68, height: 62 - breathe))
        if skin == .orange {
            ctx.setStrokeColor(UIColor(red: 0.85, green: 0.45, blue: 0.15, alpha: 1).cgColor)
            ctx.setLineWidth(6)
            for i in 0..<3 {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: -50 + CGFloat(i) * 8, y: -78 + CGFloat(i) * 16))
                ctx.addLine(to: CGPoint(x: -34 + CGFloat(i) * 8, y: -72 + CGFloat(i) * 16))
                ctx.strokePath()
            }
        }

        // 头（带歪头）
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -96 + breathe)
        ctx.rotate(by: tilt)
        // 耳朵
        for side: CGFloat in [-1, 1] {
            ctx.setFillColor(skin.ear.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: side * 26, y: -34))
            ctx.addLine(to: CGPoint(x: side * 52, y: -78))
            ctx.addLine(to: CGPoint(x: side * 58, y: -26))
            ctx.closePath(); ctx.fillPath()
            ctx.setFillColor(UIColor(red: 1, green: 0.62, blue: 0.72, alpha: 1).cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: side * 36, y: -38))
            ctx.addLine(to: CGPoint(x: side * 49, y: -64))
            ctx.addLine(to: CGPoint(x: side * 51, y: -32))
            ctx.closePath(); ctx.fillPath()
        }
        ctx.setFillColor(skin.body.cgColor)
        ctx.fillEllipse(in: CGRect(x: -56, y: -56, width: 112, height: 100))
        if skin == .ragdoll {
            ctx.setFillColor(UIColor(red: 0.45, green: 0.32, blue: 0.24, alpha: 0.9).cgColor)
            ctx.fillEllipse(in: CGRect(x: -56, y: -56, width: 44, height: 62))
            ctx.fillEllipse(in: CGRect(x: 12, y: -56, width: 44, height: 62))
            ctx.setFillColor(skin.body.cgColor)
            ctx.fillEllipse(in: CGRect(x: -30, y: -18, width: 60, height: 56))
        }
        // 眼睛
        for side: CGFloat in [-1, 1] {
            let ex = side * 24
            if blinking {
                ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.75).cgColor)
                ctx.setLineWidth(4); ctx.setLineCap(.round)
                ctx.beginPath()
                if reacting { // 生气斜眼
                    ctx.move(to: CGPoint(x: ex - 11, y: -14 + (side < 0 ? 5 : 0)))
                    ctx.addLine(to: CGPoint(x: ex + 11, y: -14 + (side < 0 ? 0 : 5)))
                } else {
                    ctx.move(to: CGPoint(x: ex - 11, y: -10))
                    ctx.addQuadCurve(to: CGPoint(x: ex + 11, y: -10), control: CGPoint(x: ex, y: -2))
                }
                ctx.strokePath()
            } else {
                ctx.setFillColor(skin.eye.cgColor)
                ctx.fillEllipse(in: CGRect(x: ex - 10, y: -24, width: 20, height: 26))
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: ex - 4.5, y: -19, width: 9, height: 17))
                ctx.setFillColor(UIColor.white.cgColor)
                ctx.fillEllipse(in: CGRect(x: ex - 6, y: -22, width: 6, height: 6))
            }
        }
        // 鼻子嘴巴
        ctx.setFillColor(UIColor(red: 1, green: 0.45, blue: 0.58, alpha: 1).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: -6, y: 6)); ctx.addLine(to: CGPoint(x: 6, y: 6)); ctx.addLine(to: CGPoint(x: 0, y: 13))
        ctx.closePath(); ctx.fillPath()
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(3); ctx.setLineCap(.round)
        ctx.beginPath()
        if reacting {
            ctx.move(to: CGPoint(x: -9, y: 26)); ctx.addQuadCurve(to: CGPoint(x: 9, y: 26), control: CGPoint(x: 0, y: 18))
        } else {
            ctx.move(to: CGPoint(x: 0, y: 13)); ctx.addQuadCurve(to: CGPoint(x: -11, y: 22), control: CGPoint(x: -6, y: 20))
            ctx.move(to: CGPoint(x: 0, y: 13)); ctx.addQuadCurve(to: CGPoint(x: 11, y: 22), control: CGPoint(x: 6, y: 20))
        }
        ctx.strokePath()
        // 腮红 + 胡须
        ctx.setFillColor(UIColor(red: 1, green: 0.6, blue: 0.7, alpha: 0.45).cgColor)
        ctx.fillEllipse(in: CGRect(x: -50, y: 8, width: 20, height: 12))
        ctx.fillEllipse(in: CGRect(x: 30, y: 8, width: 20, height: 12))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(2.5)
        for side: CGFloat in [-1, 1] {
            for i in 0..<3 {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: side * 34, y: 10 + CGFloat(i) * 7))
                ctx.addLine(to: CGPoint(x: side * 62, y: 4 + CGFloat(i) * 9))
                ctx.strokePath()
            }
        }
        ctx.restoreGState()

        // 前爪（打字交替敲）
        for side: CGFloat in [-1, 1] {
            let active = (side == pawSide)
            let lift = (typing || reacting) && active ? pawAnim * 36 : 0
            let px = side * 34 - 17
            let py = -30 - lift
            ctx.setFillColor(skin.body.cgColor)
            ctx.fillEllipse(in: CGRect(x: px, y: py, width: 34, height: 30))
            ctx.setFillColor(skin.belly.cgColor)
            ctx.fillEllipse(in: CGRect(x: px + 6, y: py + 14, width: 22, height: 14))
        }
        // 脚
        ctx.setFillColor(skin.body.cgColor)
        ctx.fillEllipse(in: CGRect(x: -64, y: -18, width: 40, height: 20))
        ctx.fillEllipse(in: CGRect(x: 24, y: -18, width: 40, height: 20))

        ctx.restoreGState()
    }
}
